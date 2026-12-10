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
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

/**
 * Testes de segurança que rodam no pipeline (shift-left): se alguém abrir a API sem token,
 * reabrir o Actuator ou vazar dado pessoal na resposta, o build quebra.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "management.server.port=0",
            "spring.security.user.password=test-only-password",
            "pix.anti-enumeration.capacity=6",
            "pix.anti-enumeration.refill-per-minute=1"
        })
class PixApiSecurityTests {

    private static final String ISSUER = "https://auth.test.paynorte";
    private static final String AUDIENCE = "pix-api";
    private static final KeyPair KEYS = rsaKeyPair();
    private static final KeyPair OTHER_KEYS = rsaKeyPair();

    private final HttpClient http = HttpClient.newHttpClient();

    @Value("${local.server.port}")
    int port;

    @Value("${local.management.port}")
    int managementPort;

    @DynamicPropertySource
    static void jwtProperties(DynamicPropertyRegistry registry) throws Exception {
        Path pem = Files.createTempFile("pix-api-test", ".pem");
        String body = Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII))
                .encodeToString(KEYS.getPublic().getEncoded());
        Files.writeString(pem, "-----BEGIN PUBLIC KEY-----\n" + body + "\n-----END PUBLIC KEY-----\n");
        registry.add("pix.security.jwt.public-key", () -> "file:" + pem);
        registry.add("pix.security.jwt.issuer", () -> ISSUER);
        registry.add("pix.security.jwt.audience", () -> AUDIENCE);
    }

    // ---------- helpers ----------
    private static KeyPair rsaKeyPair() {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(2048);
            return g.generateKeyPair();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String token(String clientId, String scope, String issuer, String audience,
                                Instant expires, KeyPair signer) throws Exception {
        JWTClaimsSet claims = new JWTClaimsSet.Builder()
                .issuer(issuer).audience(List.of(audience)).subject(clientId)
                .claim("client_id", clientId).claim("scope", scope)
                .issueTime(new Date()).expirationTime(Date.from(expires)).build();
        SignedJWT jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims);
        jwt.sign(new RSASSASigner((RSAPrivateKey) signer.getPrivate()));
        return jwt.serialize();
    }

    private static String validToken(String clientId) throws Exception {
        return token(clientId, "pix.keys.read", ISSUER, AUDIENCE, Instant.now().plusSeconds(300), KEYS);
    }

    private HttpResponse<String> get(int p, String path, String bearer, boolean basicAuth) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://localhost:" + p + path)).GET();
        if (bearer != null) {
            b.header("Authorization", "Bearer " + bearer);
        }
        if (basicAuth) {
            String t = Base64.getEncoder().encodeToString("actuator:test-only-password".getBytes(StandardCharsets.UTF_8));
            b.header("Authorization", "Basic " + t);
        }
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

    // ---------- Actuator ----------
    @Test
    void healthProbesArePublicOnManagementPort() throws Exception {
        assertThat(get(managementPort, "/actuator/health/liveness", null, false).statusCode()).isEqualTo(200);
        assertThat(get(managementPort, "/actuator/health/readiness", null, false).statusCode()).isEqualTo(200);
    }

    @Test
    void actuatorIsNotServedOnPublicPort() throws Exception {
        assertThat(get(port, "/actuator/health", null, false).statusCode()).isIn(401, 403, 404);
        assertThat(get(port, "/actuator/info", null, true).statusCode()).isIn(403, 404);
    }

    @Test
    void sensitiveActuatorEndpointsRequireAuthentication() throws Exception {
        assertThat(get(managementPort, "/actuator/info", null, false).statusCode()).isEqualTo(401);
        assertThat(get(managementPort, "/actuator/prometheus", null, false).statusCode()).isEqualTo(401);
        assertThat(get(managementPort, "/actuator/info", null, true).statusCode()).isEqualTo(200);
    }

    @Test
    void dangerousActuatorEndpointsAreNotExposed() throws Exception {
        for (String path : new String[] {"/actuator/env", "/actuator/heapdump", "/actuator/threaddump", "/actuator/configprops"}) {
            assertThat(get(managementPort, path, null, true).statusCode()).as(path).isEqualTo(404);
        }
    }

    // ---------- Autenticação da API ----------
    @Test
    void apiRequiresBearerToken() throws Exception {
        assertThat(get(port, "/api/v1/pix/keys/12345678909", null, false).statusCode()).isEqualTo(401);
    }

    @Test
    void apiRejectsActuatorBasicCredentials() throws Exception {
        assertThat(get(port, "/api/v1/pix/keys/12345678909", null, true).statusCode()).isEqualTo(403);
    }

    @Test
    void apiRejectsTokensThatFailValidation() throws Exception {
        Instant future = Instant.now().plusSeconds(300);
        String forged = token("client-a", "pix.keys.read", ISSUER, AUDIENCE, future, OTHER_KEYS);
        String expired = token("client-a", "pix.keys.read", ISSUER, AUDIENCE, Instant.now().minusSeconds(120), KEYS);
        String wrongIssuer = token("client-a", "pix.keys.read", "https://evil.example", AUDIENCE, future, KEYS);
        String wrongAudience = token("client-a", "pix.keys.read", ISSUER, "other-api", future, KEYS);
        for (String t : new String[] {forged, expired, wrongIssuer, wrongAudience, "not-a-jwt"}) {
            assertThat(get(port, "/api/v1/pix/keys/12345678909", t, false).statusCode()).isEqualTo(401);
        }
    }

    @Test
    void apiRequiresReadScope() throws Exception {
        String noScope = token("client-a", "payments.write", ISSUER, AUDIENCE, Instant.now().plusSeconds(300), KEYS);
        assertThat(get(port, "/api/v1/pix/keys/12345678909", noScope, false).statusCode()).isEqualTo(403);
    }

    // ---------- Comportamento da API ----------
    @Test
    void keyLookupReturnsMaskedData() throws Exception {
        HttpResponse<String> r = get(port, "/api/v1/pix/keys/12345678909", validToken("client-a"), false);
        assertThat(r.statusCode()).isEqualTo(200);
        assertThat(r.body()).contains("***.456.789-**").doesNotContain("12345678909").doesNotContain("Silva Souza");
    }

    @Test
    void invalidKeyFormatIsRejected() throws Exception {
        assertThat(get(port, "/api/v1/pix/keys/'%20OR%201=1--", validToken("client-b"), false).statusCode()).isEqualTo(400);
    }

    @Test
    void enumerationIsThrottledPerAuthenticatedClient() throws Exception {
        // capacidade 6, chave inexistente custa 3 -> a 3a tentativa já é bloqueada
        String enumerator = validToken("enumerator-client");
        assertThat(get(port, "/api/v1/pix/keys/00000000001", enumerator, false).statusCode()).isEqualTo(404);
        assertThat(get(port, "/api/v1/pix/keys/00000000002", enumerator, false).statusCode()).isEqualTo(404);
        HttpResponse<String> blocked = get(port, "/api/v1/pix/keys/00000000003", enumerator, false);
        assertThat(blocked.statusCode()).isEqualTo(429);
        assertThat(blocked.headers().firstValue("Retry-After")).isPresent();
        // outro cliente autenticado não é afetado
        assertThat(get(port, "/api/v1/pix/keys/12345678909", validToken("legit-client"), false).statusCode()).isEqualTo(200);
    }
    // ---------- Swagger / OpenAPI ----------
    @Test
    void apiDocsRequireCredentialAndLiveOnlyOnManagementPort() throws Exception {
        assertThat(get(managementPort, "/actuator/openapi", null, false).statusCode()).isEqualTo(401);
        assertThat(get(managementPort, "/actuator/swagger-ui", null, false).statusCode()).isEqualTo(401);
        assertThat(get(port, "/v3/api-docs", null, false).statusCode()).isIn(401, 403, 404);
        assertThat(get(port, "/swagger-ui/index.html", null, false).statusCode()).isIn(401, 403, 404);
        HttpResponse<String> docs = get(managementPort, "/actuator/openapi", null, true);
        assertThat(docs.statusCode()).isEqualTo(200);
        assertThat(docs.body()).contains("/api/v1/pix/keys/{key}").contains("mutualTLS").doesNotContain("/actuator/");
    }

    @Test
    void swaggerUiIsReadOnly() throws Exception {
        HttpResponse<String> cfg = get(managementPort, "/actuator/swagger-ui/swagger-config", null, true);
        assertThat(cfg.statusCode()).isEqualTo(200);
        assertThat(cfg.body()).contains("\"supportedSubmitMethods\":[]");
    }
}
