package br.com.paynorte.pixapi;

import static org.assertj.core.api.Assertions.assertThat;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPrivateKey;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

/** Pagamento Pix: escopo próprio, idempotência, limites e nenhum dado pessoal completo na resposta. */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "management.server.port=0",
            "spring.security.user.password=test-only-password",
            // limite noturno igual ao diurno: o resultado não depende da hora em que o teste roda
            "pix.payments.night-max-amount=50000.00"
        })
class PixPaymentTests {

    private static final String ISSUER = "https://auth.test.paynorte";
    private static final String AUDIENCE = "pix-api";
    private static final KeyPair KEYS;

    static {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(2048);
            KEYS = g.generateKeyPair();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private final HttpClient http = HttpClient.newHttpClient();

    @Value("${local.server.port}")
    int port;

    @DynamicPropertySource
    static void jwtProperties(DynamicPropertyRegistry registry) throws Exception {
        Path pem = Files.createTempFile("pix-api-pay-test", ".pem");
        String body = Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII))
                .encodeToString(KEYS.getPublic().getEncoded());
        Files.writeString(pem, "-----BEGIN PUBLIC KEY-----\n" + body + "\n-----END PUBLIC KEY-----\n");
        registry.add("pix.security.jwt.public-key", () -> "file:" + pem);
        registry.add("pix.security.jwt.issuer", () -> ISSUER);
        registry.add("pix.security.jwt.audience", () -> AUDIENCE);
    }

    private static String token(String clientId, String scope) throws Exception {
        JWTClaimsSet claims = new JWTClaimsSet.Builder()
                .issuer(ISSUER).audience(List.of(AUDIENCE)).subject(clientId)
                .claim("client_id", clientId).claim("scope", scope)
                .issueTime(new Date()).expirationTime(Date.from(Instant.now().plusSeconds(300))).build();
        SignedJWT jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims);
        jwt.sign(new RSASSASigner((RSAPrivateKey) KEYS.getPrivate()));
        return jwt.serialize();
    }

    private HttpResponse<String> pay(String bearer, String idempotencyKey, String json) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1/pix/payments"))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(json));
        if (bearer != null) {
            b.header("Authorization", "Bearer " + bearer);
        }
        if (idempotencyKey != null) {
            b.header("Idempotency-Key", idempotencyKey);
        }
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

    private static String body(String key, String amount) {
        return "{\"key\":\"" + key + "\",\"amount\":" + amount + ",\"description\":\"teste\"}";
    }

    private static String idem() {
        return UUID.randomUUID().toString();
    }

    @Test
    void paymentRequiresTokenAndWriteScope() throws Exception {
        assertThat(pay(null, idem(), body("12345678909", "10.00")).statusCode()).isEqualTo(401);
        assertThat(pay(token("psp-a", "pix.keys.read"), idem(), body("12345678909", "10.00")).statusCode()).isEqualTo(403);
    }

    @Test
    void settledPaymentReturnsEndToEndIdAndMaskedReceiver() throws Exception {
        HttpResponse<String> r = pay(token("psp-a", "pix.payments.write"), idem(), body("12345678909", "150.75"));
        assertThat(r.statusCode()).isEqualTo(201);
        assertThat(r.body()).contains("\"status\":\"LIQUIDADO\"").containsPattern("\"endToEndId\":\"E99999001\\d{12}[A-Za-z0-9]{11}\"")
                .contains("***.456.789-**").doesNotContain("12345678909").doesNotContain("Silva Souza");
    }

    @Test
    void retryWithSameIdempotencyKeyDoesNotPayTwice() throws Exception {
        String t = token("psp-b", "pix.payments.write");
        String key = idem();
        HttpResponse<String> first = pay(t, key, body("+5585999990000", "42.00"));
        HttpResponse<String> retry = pay(t, key, body("+5585999990000", "42.00"));
        assertThat(first.statusCode()).isEqualTo(201);
        assertThat(retry.statusCode()).isEqualTo(201);
        assertThat(retry.headers().firstValue("Idempotent-Replayed")).contains("true");
        assertThat(retry.body()).isEqualTo(first.body());
        assertThat(pay(t, key, body("+5585999990000", "43.00")).statusCode()).isEqualTo(409);
    }

    @Test
    void businessRulesAreEnforced() throws Exception {
        String t = token("psp-c", "pix.payments.write");
        assertThat(pay(t, idem(), body("00000000001", "10.00")).statusCode()).isEqualTo(422);  // chave inexistente
        assertThat(pay(t, idem(), body("11222333000181", "60000.00")).statusCode()).isEqualTo(422); // acima do limite
        assertThat(pay(t, idem(), body("11222333000181", "12000.00")).statusCode()).isEqualTo(202); // antifraude
    }

    @Test
    void invalidRequestsAreRejected() throws Exception {
        String t = token("psp-d", "pix.payments.write");
        assertThat(pay(t, null, body("12345678909", "10.00")).statusCode()).isEqualTo(400);       // sem Idempotency-Key
        assertThat(pay(t, "x", body("12345678909", "10.00")).statusCode()).isEqualTo(400);        // chave curta demais
        assertThat(pay(t, idem(), body("12345678909", "0.00")).statusCode()).isEqualTo(400);      // valor zero
        assertThat(pay(t, idem(), body("12345678909", "10.001")).statusCode()).isEqualTo(400);    // 3 casas decimais
        assertThat(pay(t, idem(), body("<script>", "10.00")).statusCode()).isEqualTo(400);        // chave inválida
    }
}
