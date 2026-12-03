package br.com.paynorte.pixapi.config;

import static org.assertj.core.api.Assertions.assertThat;

import java.math.BigInteger;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.cert.X509Certificate;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Base64;
import java.util.Date;
import org.bouncycastle.asn1.x500.X500Name;
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter;
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder;
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

/**
 * Caminho "atrás do balanceador": o ALB valida o mTLS e repassa o certificado num cabeçalho.
 * O filtro só confia no cabeçalho quando ele foi configurado explicitamente.
 */
class CertificateBoundTokenFilterTests {

    private static final String HEADER = "X-Amzn-Mtls-Clientcert-Leaf";
    private static final X509Certificate CERT = selfSigned();

    @Test
    void acceptsCertificateFromConfiguredBalancerHeader() throws Exception {
        MockHttpServletRequest req = api();
        req.addHeader(HEADER, URLEncoder.encode(pem(CERT), StandardCharsets.UTF_8));
        MockHttpServletResponse res = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        new CertificateBoundTokenFilter(HEADER).doFilter(req, res, chain);

        assertThat(chain.getRequest()).isNotNull();
        assertThat(req.getAttribute(CertificateBoundTokenFilter.CERT_ATTRIBUTE)).isInstanceOf(X509Certificate[].class);
        assertThat(req.getAttribute(CertificateBoundTokenFilter.THUMBPRINT_ATTRIBUTE))
                .isEqualTo(CertificateBoundTokenFilter.thumbprint(CERT));
    }

    @Test
    void acceptsAlbEncodingThatKeepsPlusSignsLiteral() throws Exception {
        // Formato real do ALB: URL-encoded, mas com '+', '=' e '/' sem codificar.
        String alb = URLEncoder.encode(pem(CERT), StandardCharsets.UTF_8)
                .replace("%2B", "+").replace("%3D", "=").replace("%2F", "/");
        assertThat(alb).contains("+");
        MockHttpServletRequest req = api();
        req.addHeader(HEADER, alb);
        MockHttpServletResponse res = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        new CertificateBoundTokenFilter(HEADER).doFilter(req, res, chain);

        assertThat(chain.getRequest()).isNotNull();
        assertThat(req.getAttribute(CertificateBoundTokenFilter.THUMBPRINT_ATTRIBUTE))
                .isEqualTo(CertificateBoundTokenFilter.thumbprint(CERT));
    }

    @Test
    void ignoresBalancerHeaderWhenNotConfigured() throws Exception {
        MockHttpServletRequest req = api();
        req.addHeader(HEADER, URLEncoder.encode(pem(CERT), StandardCharsets.UTF_8));
        MockHttpServletResponse res = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        new CertificateBoundTokenFilter("").doFilter(req, res, chain);

        assertThat(res.getStatus()).isEqualTo(401);
        assertThat(chain.getRequest()).isNull();
    }

    @Test
    void rejectsMalformedCertificateHeader() throws Exception {
        MockHttpServletRequest req = api();
        req.addHeader(HEADER, "-----BEGIN%20CERTIFICATE-----lixo");
        MockHttpServletResponse res = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        new CertificateBoundTokenFilter(HEADER).doFilter(req, res, chain);

        assertThat(res.getStatus()).isEqualTo(401);
        assertThat(res.getContentAsString()).contains("certificado de cliente obrigatório");
        assertThat(res.getHeader("WWW-Authenticate")).contains("invalid_token");
    }

    @Test
    void doesNotApplyOutsideTheApi() throws Exception {
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/actuator/health");
        MockHttpServletResponse res = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        new CertificateBoundTokenFilter(HEADER).doFilter(req, res, chain);

        assertThat(chain.getRequest()).isNotNull();
        assertThat(res.getStatus()).isEqualTo(200);
    }

    private static MockHttpServletRequest api() {
        return new MockHttpServletRequest("GET", "/api/v1/pix/keys/12345678909");
    }

    private static String pem(X509Certificate cert) throws Exception {
        return "-----BEGIN CERTIFICATE-----\n"
                + Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII)).encodeToString(cert.getEncoded())
                + "\n-----END CERTIFICATE-----\n";
    }

    private static X509Certificate selfSigned() {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(2048);
            KeyPair kp = g.generateKeyPair();
            Instant now = Instant.now();
            var b = new JcaX509v3CertificateBuilder(new X500Name("CN=psp-demo"), BigInteger.ONE,
                    Date.from(now.minus(1, ChronoUnit.HOURS)), Date.from(now.plus(1, ChronoUnit.DAYS)),
                    new X500Name("CN=psp-demo"), kp.getPublic());
            return new JcaX509CertificateConverter().getCertificate(
                    b.build(new JcaContentSignerBuilder("SHA256withRSA").build(kp.getPrivate())));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
