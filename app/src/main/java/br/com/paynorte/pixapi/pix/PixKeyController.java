package br.com.paynorte.pixapi.pix;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.servlet.http.HttpServletRequest;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Optional;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/pix/keys")
@Tag(name = "Chaves Pix", description = "Consulta de chaves Pix com dados mascarados e proteção contra enumeração")
public class PixKeyController {

    /** Log de auditoria separado: vai para o SIEM com retenção própria. Sem PII. */
    private static final Logger AUDIT = LoggerFactory.getLogger("AUDIT");
    private static final Pattern CLIENT_ID = Pattern.compile("^[A-Za-z0-9_.:-]{1,128}$");

    public record PixKeyResponse(String keyType, String key, String ownerName, String document,
                                 String ispb, String bank) {}

    private final PixKeyDirectory directory;
    private final LookupRateLimiter limiter;

    public PixKeyController(PixKeyDirectory directory, LookupRateLimiter limiter) {
        this.directory = directory;
        this.limiter = limiter;
    }

    @GetMapping("/{key}")
    @Operation(summary = "Consulta uma chave Pix",
            description = "Exige mTLS com certificado da PayNorte e JWT com escopo pix.keys.read vinculado ao "
                    + "certificado (cnf.x5t#S256). Retorna somente dados mascarados (Manual de Segurança do SFN, "
                    + "vol. II, seção 6, item 5). Consultas a chaves inexistentes consomem mais do limite do cliente.")
    @ApiResponse(responseCode = "200", description = "Chave encontrada (dados mascarados)")
    @ApiResponse(responseCode = "400", description = "Formato de chave inválido")
    @ApiResponse(responseCode = "401", description = "Sem certificado, token ausente/inválido ou não vinculado ao certificado")
    @ApiResponse(responseCode = "403", description = "Token sem o escopo pix.keys.read")
    @ApiResponse(responseCode = "404", description = "Chave não encontrada")
    @ApiResponse(responseCode = "429", description = "Limite de consultas do cliente excedido (token bucket)")
    public ResponseEntity<?> lookup(@Parameter(description = "CPF, CNPJ, e-mail, celular (+55...) ou chave aleatória")
                                    @PathVariable String key,
                                    @Parameter(hidden = true) @AuthenticationPrincipal Jwt jwt,
                                    @Parameter(hidden = true) HttpServletRequest request) {
        // Cliente autenticado pelo token (client credentials): não dá para forjar trocando um header.
        String clientId = clientIdFrom(jwt);

        long wait = limiter.secondsUntilAllowed(clientId);
        if (wait > 0) {
            audit(clientId, "n/a", key, "RATE_LIMITED");
            ProblemDetail pd = problem(HttpStatus.TOO_MANY_REQUESTS,
                    "Limite de consultas excedido para este cliente.", request);
            return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
                    .header("Retry-After", String.valueOf(wait)).body(pd);
        }

        Optional<PixKeyType> type = PixKeyType.detect(key);
        if (type.isEmpty()) {
            limiter.charge(clientId, false);
            audit(clientId, "INVALID", key, "INVALID_FORMAT");
            return ResponseEntity.badRequest()
                    .body(problem(HttpStatus.BAD_REQUEST, "Formato de chave Pix inválido.", request));
        }

        Optional<PixKeyDirectory.Entry> entry = directory.find(key);
        limiter.charge(clientId, entry.isPresent());
        audit(clientId, type.get().name(), key, entry.isPresent() ? "FOUND" : "NOT_FOUND");

        return entry
                .<ResponseEntity<?>>map(e -> ResponseEntity.ok(new PixKeyResponse(
                        type.get().name(), Masking.key(type.get(), key), Masking.name(e.ownerName()),
                        Masking.document(e.document()), e.ispb(), e.bank())))
                .orElseGet(() -> ResponseEntity.status(HttpStatus.NOT_FOUND)
                        .body(problem(HttpStatus.NOT_FOUND, "Chave Pix não encontrada.", request)));
    }

    /** client_id (padrão OAuth2), depois azp e sub. Valor fora do padrão é tratado como suspeito. */
    static String clientIdFrom(Jwt jwt) {
        for (String claim : new String[] {"client_id", "azp", "sub"}) {
            String value = jwt.getClaimAsString(claim);
            if (value != null && !value.isBlank()) {
                return CLIENT_ID.matcher(value).matches() ? value : "invalid-client";
            }
        }
        return "unknown-client";
    }

    private static ProblemDetail problem(HttpStatus status, String detail, HttpServletRequest req) {
        ProblemDetail pd = ProblemDetail.forStatusAndDetail(status, detail);
        // Não ecoa a chave consultada (evita refletir entrada do usuário / PII na resposta).
        pd.setInstance(URI.create("/api/v1/pix/keys"));
        return pd;
    }

    private static void audit(String clientId, String keyType, String key, String outcome) {
        AUDIT.atInfo()
                .addKeyValue("event", "pix.key.lookup")
                .addKeyValue("client_id", clientId)
                .addKeyValue("key_type", keyType)
                .addKeyValue("key_hash", sha256Prefix(key))
                .addKeyValue("outcome", outcome)
                .log("pix key lookup");
    }

    private static String sha256Prefix(String value) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest).substring(0, 16);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
