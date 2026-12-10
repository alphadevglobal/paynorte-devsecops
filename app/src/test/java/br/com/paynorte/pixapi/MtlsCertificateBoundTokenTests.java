package br.com.paynorte.pixapi;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import br.com.paynorte.pixapi.config.CertificateBoundTokenFilter;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.io.IOException;
import java.math.BigInteger;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.cert.X509Certificate;
import java.security.interfaces.RSAPrivateKey;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Base64;
import java.util.Date;
import java.util.List;
import java.util.Map;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.TrustManagerFactory;
import org.bouncycastle.asn1.x500.X500Name;
import org.bouncycastle.asn1.x509.BasicConstraints;
import org.bouncycastle.asn1.x509.ExtendedKeyUsage;
import org.bouncycastle.asn1.x509.Extension;
import org.bouncycastle.asn1.x509.GeneralName;
import org.bouncycastle.asn1.x509.GeneralNames;
import org.bouncycastle.asn1.x509.KeyPurposeId;
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter;
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder;
import org.bouncycastle.openssl.jcajce.JcaPEMWriter;
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

/**
 * mTLS de ponta a ponta (perfil "mtls", TLS real na porta da API):
 * sem certificado não entra; com certificado de outra CA o handshake falha; e o token só vale
 * junto do certificado ao qual foi vinculado (RFC 8705, cnf.x5t#S256).
 */
@ActiveProfiles("mtls")
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"server.port=0", "management.server.port=0", "spring.security.user.password=test-only-password"})
class MtlsCertificateBoundTokenTests {

    private static final String ISSUER = "https://auth.test.paynorte";
    private static final String AUDIENCE = "pix-api";
    private static final KeyPair JWT_KEYS = rsa();

    private static final KeyPair CA_KEYS = rsa();
    private static final X509Certificate CA = cert("CN=PayNorte Test CA", CA_KEYS, "CN=PayNorte Test CA", CA_KEYS, true, null);
    private static final KeyPair SERVER_KEYS = rsa();
    private static final X509Certificate SERVER = cert("CN=pix-api", SERVER_KEYS, "CN=PayNorte Test CA", CA_KEYS, false, KeyPurposeId.id_kp_serverAuth);
    private static final KeyPair CLIENT_KEYS = rsa();
    private static final X509Certificate CLIENT = cert("CN=psp-demo", CLIENT_KEYS, "CN=PayNorte Test CA", CA_KEYS, false, KeyPurposeId.id_kp_clientAuth);
    private static final KeyPair OTHER_CLIENT_KEYS = rsa();
    private static final X509Certificate OTHER_CLIENT = cert("CN=psp-other", OTHER_CLIENT_KEYS, "CN=PayNorte Test CA", CA_KEYS, false, KeyPurposeId.id_kp_clientAuth);
    private static final KeyPair ROGUE_CA_KEYS = rsa();
    private static final X509Certificate ROGUE_CLIENT = cert("CN=psp-demo", rsa(), "CN=Rogue CA", ROGUE_CA_KEYS, false, KeyPurposeId.id_kp_clientAuth);

    @Value("${local.server.port}")
    int port;

    @DynamicPropertySource
    static void properties(DynamicPropertyRegistry registry) throws Exception {
        Path dir = Files.createTempDirectory("pix-api-mtls");
        String serverCert = "file:" + pem(dir, "tls.crt", SERVER);
        String serverKey = "file:" + pem(dir, "tls.key", SERVER_KEYS.getPrivate());
        String caCert = "file:" + pem(dir, "ca.crt", CA);
        String jwtKey = "file:" + pem(dir, "jwt.pem", JWT_KEYS.getPublic());
        registry.add("spring.ssl.bundle.pem.pix-api.keystore.certificate", () -> serverCert);
        registry.add("spring.ssl.bundle.pem.pix-api.keystore.private-key", () -> serverKey);
        registry.add("spring.ssl.bundle.pem.pix-api.truststore.certificate", () -> caCert);
        registry.add("spring.ssl.bundle.pem.pix-api.reload-on-update", () -> "false");
        registry.add("pix.security.jwt.public-key", () -> jwtKey);
        registry.add("pix.security.jwt.issuer", () -> ISSUER);
        registry.add("pix.security.jwt.audience", () -> AUDIENCE);
    }

    // ---------- cenários ----------
    @Test
    void validCertificateAndBoundTokenIsAccepted() throws Exception {
        var r = get(client(CLIENT, CLIENT_KEYS), boundToken(CLIENT));
        assertThat(r.statusCode()).isEqualTo(200);
        assertThat(r.body()).contains("***");
    }

    @Test
    void requestWithoutClientCertificateIsRejected() throws Exception {
        var r = get(client(null, null), boundToken(CLIENT));
        assertThat(r.statusCode()).isEqualTo(401);
        assertThat(r.body()).contains("certificado de cliente obrigatório");
    }

    @Test
    void stolenTokenUsedWithAnotherValidCertificateIsRejected() throws Exception {
        // atacante tem certificado válido de outro PSP e o token roubado do psp-demo
        var r = get(client(OTHER_CLIENT, OTHER_CLIENT_KEYS), boundToken(CLIENT));
        assertThat(r.statusCode()).isEqualTo(401);
        assertThat(r.headers().firstValue("WWW-Authenticate")).hasValueSatisfying(v -> assertThat(v).contains("invalid_token"));
        assertThat(r.body()).doesNotContain("***");
    }

    @Test
    void tokenWithoutCertificateBindingIsRejected() throws Exception {
        var r = get(client(CLIENT, CLIENT_KEYS), token(null));
        assertThat(r.statusCode()).isEqualTo(401);
        assertThat(r.headers().firstValue("WWW-Authenticate")).hasValueSatisfying(v -> assertThat(v).contains("invalid_token"));
    }

    @Test
    void certificateFromUntrustedCaIsNotAccepted() throws Exception {
        // cadeia não confiável: o servidor não aceita o certificado e a API recusa
        var r = get(client(ROGUE_CLIENT, rsa()), boundToken(CLIENT));
        assertThat(r.statusCode()).isEqualTo(401);
        assertThat(r.body()).contains("certificado de cliente obrigatório");
    }

    @Test
    void plainHttpIsNotServed() throws Exception {
        HttpClient plain = HttpClient.newHttpClient();
        HttpRequest req = HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1/pix/keys/12345678909")).build();
        HttpResponse<String> r = plain.send(req, HttpResponse.BodyHandlers.ofString());
        assertThat(r.statusCode()).isEqualTo(400);   // Tomcat: "esta porta exige TLS"
        assertThat(r.body()).doesNotContain("***");
    }

    @Test
    void legacyTlsVersionsAreRefused() throws Exception {
        SSLContext ctx = sslContext(CLIENT, CLIENT_KEYS);
        SSLParameters params = new SSLParameters();
        params.setProtocols(new String[] {"TLSv1.1"});
        HttpClient old = HttpClient.newBuilder().sslContext(ctx).sslParameters(params).build();
        HttpRequest req = HttpRequest.newBuilder(URI.create("https://localhost:" + port + "/api/v1/pix/keys/12345678909")).build();
        assertThatThrownBy(() -> old.send(req, HttpResponse.BodyHandlers.ofString())).isInstanceOf(IOException.class);
    }

    // ---------- helpers ----------
    private HttpResponse<String> get(HttpClient client, String bearer) throws Exception {
        HttpRequest req = HttpRequest.newBuilder(URI.create("https://localhost:" + port + "/api/v1/pix/keys/12345678909"))
                .header("Authorization", "Bearer " + bearer).GET().build();
        return client.send(req, HttpResponse.BodyHandlers.ofString());
    }

    private static HttpClient client(X509Certificate cert, KeyPair keys) throws Exception {
        return HttpClient.newBuilder().sslContext(sslContext(cert, keys)).build();
    }

    private static SSLContext sslContext(X509Certificate cert, KeyPair keys) throws Exception {
        KeyStore trust = KeyStore.getInstance("PKCS12");
        trust.load(null, null);
        trust.setCertificateEntry("ca", CA);
        TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        tmf.init(trust);
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        KeyStore ks = KeyStore.getInstance("PKCS12");
        ks.load(null, null);
        if (cert != null) {
            ks.setKeyEntry("client", keys.getPrivate(), "x".toCharArray(), new X509Certificate[] {cert});
        }
        kmf.init(ks, "x".toCharArray());
        SSLContext ctx = SSLContext.getInstance("TLS");
        ctx.init(kmf.getKeyManagers(), tmf.getTrustManagers(), null);
        return ctx;
    }

    private static String boundToken(X509Certificate cert) throws Exception {
        return token(CertificateBoundTokenFilter.thumbprint(cert));
    }

    private static String token(String thumbprint) throws Exception {
        JWTClaimsSet.Builder claims = new JWTClaimsSet.Builder()
                .issuer(ISSUER).audience(List.of(AUDIENCE)).subject("psp-demo")
                .claim("client_id", "psp-demo").claim("scope", "pix.keys.read")
                .issueTime(new Date()).expirationTime(Date.from(Instant.now().plusSeconds(300)));
        if (thumbprint != null) {
            claims.claim("cnf", Map.of("x5t#S256", thumbprint));
        }
        SignedJWT jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims.build());
        jwt.sign(new RSASSASigner((RSAPrivateKey) JWT_KEYS.getPrivate()));
        return jwt.serialize();
    }

    private static KeyPair rsa() {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(2048);
            return g.generateKeyPair();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static X509Certificate cert(String subject, KeyPair subjectKeys, String issuer, KeyPair issuerKeys,
                                        boolean ca, KeyPurposeId usage) {
        try {
            Instant now = Instant.now();
            var b = new JcaX509v3CertificateBuilder(new X500Name(issuer), BigInteger.valueOf(System.nanoTime()),
                    Date.from(now.minus(1, ChronoUnit.HOURS)), Date.from(now.plus(1, ChronoUnit.DAYS)),
                    new X500Name(subject), subjectKeys.getPublic());
            b.addExtension(Extension.basicConstraints, true, new BasicConstraints(ca));
            if (usage != null) {
                b.addExtension(Extension.extendedKeyUsage, false, new ExtendedKeyUsage(usage));
            }
            if (usage == KeyPurposeId.id_kp_serverAuth) {
                b.addExtension(Extension.subjectAlternativeName, false,
                        new GeneralNames(new GeneralName(GeneralName.dNSName, "localhost")));
            }
            var signer = new JcaContentSignerBuilder("SHA256withRSA").build(issuerKeys.getPrivate());
            return new JcaX509CertificateConverter().getCertificate(b.build(signer));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String pem(Path dir, String name, Object obj) throws IOException {
        Path f = dir.resolve(name);
        try (var w = new JcaPEMWriter(Files.newBufferedWriter(f, StandardCharsets.US_ASCII))) {
            w.writeObject(obj);
        }
        return f.toString();
    }
}
