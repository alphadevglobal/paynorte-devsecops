package br.com.paynorte.pixapi.pix;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.math.BigDecimal;
import java.net.URI;
import java.security.SecureRandom;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Optional;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Pagamento Pix (simulação do SPI): consulta a chave no diretório, aplica limites e antifraude e
 * devolve o identificador fim a fim (endToEndId). Sem PII no log: chave em hash, recebedor
 * mascarado na resposta.
 */
@RestController
@RequestMapping("/api/v1/pix/payments")
@Tag(name = "Pagamentos Pix", description = "Pagamento por chave Pix com idempotência, limites e antifraude")
public class PixPaymentController {

    private static final Logger AUDIT = LoggerFactory.getLogger("AUDIT");
    private static final Pattern IDEMPOTENCY_KEY = Pattern.compile("^[A-Za-z0-9-]{8,64}$");
    private static final String ALNUM = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
    private static final DateTimeFormatter E2E_TIME = DateTimeFormatter.ofPattern("yyyyMMddHHmm").withZone(ZoneOffset.UTC);
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final String PAYER_ISPB = "99999001";

    public record PaymentRequest(
            @NotBlank @Size(max = 77) String key,
            @NotNull @DecimalMin("0.01") @Digits(integer = 9, fraction = 2) BigDecimal amount,
            @Size(max = 140) String description) {}

    public record PaymentResponse(String endToEndId, String status, BigDecimal amount, String receiverKeyType,
                                  String receiverKey, String receiverName, String receiverIspb) {}

    private final PixKeyDirectory directory;
    private final LookupRateLimiter limiter;
    private final PaymentPolicy policy;
    private final IdempotencyStore idempotency;

    public PixPaymentController(PixKeyDirectory directory, LookupRateLimiter limiter, PaymentPolicy policy,
                                IdempotencyStore idempotency) {
        this.directory = directory;
        this.limiter = limiter;
        this.policy = policy;
        this.idempotency = idempotency;
    }

    @PostMapping
    @Operation(summary = "Paga por chave Pix",
            description = "Exige mTLS e JWT com escopo pix.payments.write vinculado ao certificado. O cabeçalho "
                    + "Idempotency-Key evita pagamento em dobro em retentativas. Limite noturno e retenção para "
                    + "análise antifraude acima do valor de referência.")
    @ApiResponse(responseCode = "201", description = "Pagamento liquidado (endToEndId)")
    @ApiResponse(responseCode = "202", description = "Pagamento retido para análise antifraude")
    @ApiResponse(responseCode = "400", description = "Requisição inválida (valor, chave ou Idempotency-Key)")
    @ApiResponse(responseCode = "401", description = "Sem certificado, token ausente/inválido ou não vinculado")
    @ApiResponse(responseCode = "403", description = "Token sem o escopo pix.payments.write")
    @ApiResponse(responseCode = "409", description = "Idempotency-Key reutilizada com outro conteúdo")
    @ApiResponse(responseCode = "422", description = "Chave inexistente ou limite excedido")
    @ApiResponse(responseCode = "429", description = "Limite de consultas ao diretório excedido")
    public ResponseEntity<Object> pay(@Valid @RequestBody PaymentRequest body,
                                      @Parameter(description = "Identificador único da tentativa (8 a 64 caracteres)")
                                      @RequestHeader("Idempotency-Key") String idempotencyKey,
                                      @Parameter(hidden = true) @AuthenticationPrincipal Jwt jwt) {
        long started = System.nanoTime();
        String clientId = PixKeyController.clientIdFrom(jwt);
        if (!IDEMPOTENCY_KEY.matcher(idempotencyKey).matches()) {
            return respond(clientId, body, "INVALID_REQUEST", started, HttpStatus.BAD_REQUEST,
                    problem(HttpStatus.BAD_REQUEST, "Idempotency-Key inválida."), null);
        }

        String fingerprint = PixKeyController.sha256Prefix(body.key() + "|" + body.amount().toPlainString());
        Optional<IdempotencyStore.Stored> previous = idempotency.find(clientId, idempotencyKey);
        if (previous.isPresent()) {
            if (!previous.get().requestFingerprint().equals(fingerprint)) {
                return respond(clientId, body, "IDEMPOTENCY_CONFLICT", started, HttpStatus.CONFLICT,
                        problem(HttpStatus.CONFLICT, "Idempotency-Key já usada com outro pagamento."), null);
            }
            audit(clientId, body, "REPLAYED", null, started);
            return ResponseEntity.status(previous.get().status()).header("Idempotent-Replayed", "true")
                    .body(previous.get().body());
        }

        long wait = limiter.secondsUntilAllowed(clientId);
        if (wait > 0) {
            audit(clientId, body, "RATE_LIMITED", null, started);
            return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS).header("Retry-After", String.valueOf(wait))
                    .body(problem(HttpStatus.TOO_MANY_REQUESTS, "Limite de consultas excedido para este cliente."));
        }

        Optional<PixKeyType> type = PixKeyType.detect(body.key());
        if (type.isEmpty()) {
            limiter.charge(clientId, false);
            return respond(clientId, body, "INVALID_KEY", started, HttpStatus.BAD_REQUEST,
                    problem(HttpStatus.BAD_REQUEST, "Formato de chave Pix inválido."), null);
        }
        Optional<PixKeyDirectory.Entry> receiver = directory.find(body.key());
        limiter.charge(clientId, receiver.isPresent());
        if (receiver.isEmpty()) {
            return remember(clientId, idempotencyKey, fingerprint, respond(clientId, body, "KEY_NOT_FOUND", started,
                    HttpStatus.UNPROCESSABLE_CONTENT, problem(HttpStatus.UNPROCESSABLE_CONTENT, "Chave Pix não encontrada."), null));
        }

        PaymentPolicy.Decision decision = policy.decide(body.amount());
        return switch (decision) {
            case LIMIT_EXCEEDED, NIGHT_LIMIT_EXCEEDED -> remember(clientId, idempotencyKey, fingerprint,
                    respond(clientId, body, decision.name(), started, HttpStatus.UNPROCESSABLE_CONTENT,
                            problem(HttpStatus.UNPROCESSABLE_CONTENT, decision == PaymentPolicy.Decision.NIGHT_LIMIT_EXCEEDED
                                    ? "Valor acima do limite do período noturno." : "Valor acima do limite por transação."), null));
            case HELD_FOR_REVIEW, APPROVED -> {
                boolean held = decision == PaymentPolicy.Decision.HELD_FOR_REVIEW;
                simulateSettlement();
                String e2e = endToEndId();
                PixKeyDirectory.Entry r = receiver.get();
                PaymentResponse resp = new PaymentResponse(e2e, held ? "EM_ANALISE" : "LIQUIDADO", body.amount(),
                        type.get().name(), Masking.key(type.get(), body.key()), Masking.name(r.ownerName()), r.ispb());
                yield remember(clientId, idempotencyKey, fingerprint, respond(clientId, body, held ? "HELD_FOR_REVIEW" : "SETTLED",
                        started, held ? HttpStatus.ACCEPTED : HttpStatus.CREATED, resp, e2e));
            }
        };
    }

    private ResponseEntity<Object> remember(String clientId, String idempotencyKey, String fingerprint,
                                            ResponseEntity<Object> response) {
        idempotency.save(clientId, idempotencyKey,
                new IdempotencyStore.Stored(fingerprint, response.getStatusCode().value(), response.getBody()));
        return response;
    }

    private static ResponseEntity<Object> respond(String clientId, PaymentRequest body, String outcome, long started,
                                                  HttpStatus status, Object responseBody, String endToEndId) {
        audit(clientId, body, outcome, endToEndId, started);
        return ResponseEntity.status(status).body(responseBody);
    }

    /** Simula o tempo de ida e volta ao SPI (40 a 240 ms) para a latência no painel ser realista. */
    private static void simulateSettlement() {
        try {
            Thread.sleep(40L + RANDOM.nextInt(200));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /** E + ISPB do pagador (8) + data/hora UTC (12) + sequencial aleatório (11) = 32 caracteres. */
    static String endToEndId() {
        StringBuilder sb = new StringBuilder("E").append(PAYER_ISPB).append(E2E_TIME.format(Instant.now()));
        for (int i = 0; i < 11; i++) {
            sb.append(ALNUM.charAt(RANDOM.nextInt(ALNUM.length())));
        }
        return sb.toString();
    }

    private static ProblemDetail problem(HttpStatus status, String detail) {
        ProblemDetail pd = ProblemDetail.forStatusAndDetail(status, detail);
        pd.setInstance(URI.create("/api/v1/pix/payments"));
        return pd;
    }

    private static void audit(String clientId, PaymentRequest body, String outcome, String endToEndId, long started) {
        String keyType = PixKeyType.detect(body.key()).map(Enum::name).orElse("INVALID");
        var event = AUDIT.atInfo()
                .addKeyValue("event", "pix.payment")
                .addKeyValue("client_id", clientId)
                .addKeyValue("key_type", keyType)
                .addKeyValue("key_hash", PixKeyController.sha256Prefix(body.key()))
                .addKeyValue("amount", body.amount().doubleValue())
                .addKeyValue("outcome", outcome)
                .addKeyValue("duration_ms", (System.nanoTime() - started) / 1_000_000);
        if (endToEndId != null) {
            event = event.addKeyValue("end_to_end_id", endToEndId);
        }
        event.log("pix payment");
    }
}
