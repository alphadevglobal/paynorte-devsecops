package br.com.paynorte.pixapi;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;

/**
 * Testes de segurança que rodam no pipeline (shift-left): se alguém reabrir o
 * Actuator ou vazar dado pessoal na resposta, o build quebra.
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

    private final HttpClient http = HttpClient.newHttpClient();

    @Value("${local.server.port}")
    int port;

    @Value("${local.management.port}")
    int managementPort;

    private HttpResponse<String> get(int p, String path, String clientId, boolean auth) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://localhost:" + p + path)).GET();
        if (clientId != null) {
            b.header("X-Client-Id", clientId);
        }
        if (auth) {
            String token = Base64.getEncoder().encodeToString("actuator:test-only-password".getBytes(StandardCharsets.UTF_8));
            b.header("Authorization", "Basic " + token);
        }
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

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

    @Test
    void keyLookupReturnsMaskedData() throws Exception {
        HttpResponse<String> r = get(port, "/api/v1/pix/keys/12345678909", "client-a", false);
        assertThat(r.statusCode()).isEqualTo(200);
        assertThat(r.body()).contains("***.456.789-**").doesNotContain("12345678909").doesNotContain("Silva Souza");
    }

    @Test
    void invalidKeyFormatIsRejected() throws Exception {
        assertThat(get(port, "/api/v1/pix/keys/'%20OR%201=1--", "client-b", false).statusCode()).isEqualTo(400);
    }

    @Test
    void enumerationOfMissingKeysIsThrottled() throws Exception {
        // capacidade 6, chave inexistente custa 3 -> a 3a tentativa já é bloqueada
        assertThat(get(port, "/api/v1/pix/keys/00000000001", "enumerator", false).statusCode()).isEqualTo(404);
        assertThat(get(port, "/api/v1/pix/keys/00000000002", "enumerator", false).statusCode()).isEqualTo(404);
        HttpResponse<String> blocked = get(port, "/api/v1/pix/keys/00000000003", "enumerator", false);
        assertThat(blocked.statusCode()).isEqualTo(429);
        assertThat(blocked.headers().firstValue("Retry-After")).isPresent();
        // outro cliente não é afetado
        assertThat(get(port, "/api/v1/pix/keys/12345678909", "legit-client", false).statusCode()).isEqualTo(200);
    }
}
