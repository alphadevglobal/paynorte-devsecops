package br.com.paynorte.pixapi.config;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.cert.CertificateEncodingException;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.Base64;
import java.util.regex.Pattern;

/**
 * mTLS + token vinculado ao certificado (RFC 8705, "certificate-bound access tokens").
 *
 * Manual de Segurança do SFN, vol. II (Pix), seção 6, item 1: APIs acessadas por software
 * cliente devem ter criptografia e autenticação forte do cliente, "por exemplo, por meio de mTLS".
 *
 * Este filtro roda ANTES da autenticação do token, em /api/**:
 *  1. Exige certificado de cliente validado pela cadeia confiável (handshake TLS com a CA
 *     da PayNorte, ou o cabeçalho do balanceador que já validou a cadeia).
 *  2. Disponibiliza o certificado no atributo padrão da requisição.
 * Em seguida o Spring Security confere se o cnf.x5t#S256 do JWT é o SHA-256 desse certificado
 * (validador RFC 8705 embutido) e o SecurityConfig exige que todo token tenha o cnf. Token
 * vazado sem a chave privada do certificado não serve para nada.
 *
 * O cabeçalho do balanceador (ex.: ALB em modo verify: X-Amzn-Mtls-Clientcert-Leaf) só é
 * aceito quando configurado explicitamente; a rede (NetworkPolicy/Security Group) garante
 * que apenas o balanceador alcança o pod.
 */
public class CertificateBoundTokenFilter extends OncePerRequestFilter {

    private static final Logger log = LoggerFactory.getLogger(CertificateBoundTokenFilter.class);
    static final String CERT_ATTRIBUTE = "jakarta.servlet.request.X509Certificate";
    public static final String THUMBPRINT_ATTRIBUTE = "pix.mtls.thumbprint";
    private static final Pattern PEM_MARKERS = Pattern.compile("-----(BEGIN|END)[^-]*-----");

    private final String trustedHeader;

    public CertificateBoundTokenFilter(String trustedHeader) {
        this.trustedHeader = trustedHeader == null ? "" : trustedHeader.trim();
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        return !request.getRequestURI().startsWith("/api/");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        X509Certificate cert = clientCertificate(request);
        if (cert == null) {
            log.warn("requisição sem certificado de cliente recusada");
            reject(response, "certificado de cliente obrigatório (mTLS)");
            return;
        }
        request.setAttribute(CERT_ATTRIBUTE, new X509Certificate[] {cert});
        request.setAttribute(THUMBPRINT_ATTRIBUTE, thumbprint(cert));
        chain.doFilter(request, response);
    }

    private X509Certificate clientCertificate(HttpServletRequest request) {
        if (request.getAttribute(CERT_ATTRIBUTE) instanceof X509Certificate[] chain && chain.length > 0) {
            return chain[0];
        }
        if (!trustedHeader.isEmpty()) {
            String value = request.getHeader(trustedHeader);
            if (value != null && !value.isBlank()) {
                try {
                    // O ALB codifica o PEM em URL mas mantém '+' literal (caractere do base64);
                    // URLDecoder trocaria '+' por espaço e corromperia o certificado. Por isso
                    // o '+' é preservado e só o corpo base64 entre os marcadores é usado.
                    String pem = URLDecoder.decode(value.replace("+", "%2B"), StandardCharsets.UTF_8);
                    String body = PEM_MARKERS.matcher(pem).replaceAll("").replaceAll("\\s", "");
                    byte[] der = Base64.getDecoder().decode(body);
                    return (X509Certificate) CertificateFactory.getInstance("X.509")
                            .generateCertificate(new ByteArrayInputStream(der));
                } catch (CertificateException | IllegalArgumentException e) {
                    log.warn("cabeçalho de certificado inválido");
                }
            }
        }
        return null;
    }

    /** x5t#S256: SHA-256 do certificado DER em base64url sem padding (RFC 8705, seção 3.1). */
    public static String thumbprint(X509Certificate cert) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(cert.getEncoded());
            return Base64.getUrlEncoder().withoutPadding().encodeToString(digest);
        } catch (NoSuchAlgorithmException | CertificateEncodingException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void reject(HttpServletResponse response, String detail) throws IOException {
        response.setStatus(HttpStatus.UNAUTHORIZED.value());
        response.setHeader("WWW-Authenticate", "Bearer error=\"invalid_token\"");
        response.setContentType(MediaType.APPLICATION_PROBLEM_JSON_VALUE);
        response.getWriter().write("{\"type\":\"about:blank\",\"title\":\"Unauthorized\",\"status\":401,\"detail\":\""
                + detail + "\",\"instance\":\"/api/v1/pix/keys\"}");
    }
}
