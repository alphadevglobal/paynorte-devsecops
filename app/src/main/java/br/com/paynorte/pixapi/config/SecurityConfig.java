package br.com.paynorte.pixapi.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2Error;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidatorResult;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.server.resource.web.authentication.BearerTokenAuthenticationFilter;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.header.writers.DelegatingRequestMatcherHeaderWriter;
import org.springframework.security.web.header.writers.StaticHeadersWriter;
import org.springframework.security.web.servlet.util.matcher.PathPatternRequestMatcher;
import org.springframework.security.web.util.matcher.NegatedRequestMatcher;
import org.springframework.security.web.util.matcher.OrRequestMatcher;
import org.springframework.security.web.util.matcher.RequestMatcher;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.interfaces.RSAPublicKey;
import java.security.spec.X509EncodedKeySpec;
import java.util.Base64;
import org.springframework.core.io.Resource;

/**
 * Segurança da pix-api.
 *
 * API (/api/**): OAuth2 resource server. Exige JWT RS256 (fluxo client credentials, como
 * os PSPs usam), com emissor, audiência e validade conferidos, e o escopo pix.keys.read
 * (consulta) ou pix.payments.write (pagamento).
 * Em produção a chave pública vem do provedor de identidade (JWKS); no laboratório, de
 * um par de chaves gerado fora do Git (scripts/jwt-dev-keys.sh).
 *
 * mTLS (perfil "mtls"): TLS 1.2+/1.3 com certificado de cliente da CA PayNorte e token
 * vinculado ao certificado (RFC 8705). Ver CertificateBoundTokenFilter.
 *
 * Actuator e Swagger: health público (kubelet), demais endpoints (inclusive a documentação
 * OpenAPI) com usuário ACTUATOR (Secret), em porta separada não publicada e restrita por
 * NetworkPolicy.
 */
@Configuration
public class SecurityConfig {

    public static final String SCOPE_KEYS_READ = "SCOPE_pix.keys.read";
    public static final String SCOPE_PAYMENTS_WRITE = "SCOPE_pix.payments.write";

    /** Documentação (Swagger UI) na porta de gestão: precisa de CSP própria para carregar JS/CSS. */
    private static final RequestMatcher DOCS = new OrRequestMatcher(
            PathPatternRequestMatcher.withDefaults().matcher("/actuator/swagger-ui/**"),
            PathPatternRequestMatcher.withDefaults().matcher("/actuator/swagger-ui"));

    @Bean
    SecurityFilterChain securityFilterChain(HttpSecurity http,
                                            @Value("${pix.security.mtls.enabled:false}") boolean mtlsEnabled,
                                            @Value("${pix.security.mtls.trusted-client-cert-header:}") String trustedHeader)
            throws Exception {
        if (mtlsEnabled) {
            // antes do JWT: exige o certificado; o vínculo cnf.x5t#S256 é conferido na validação do token
            http.addFilterBefore(new CertificateBoundTokenFilter(trustedHeader), BearerTokenAuthenticationFilter.class);
        }
        http
            .authorizeHttpRequests(auth -> auth
                .requestMatchers("/actuator/health", "/actuator/health/**").permitAll()
                .requestMatchers("/actuator/**").hasRole("ACTUATOR")
                .requestMatchers(HttpMethod.GET, "/api/v1/pix/keys/**").hasAuthority(SCOPE_KEYS_READ)
                .requestMatchers(HttpMethod.POST, "/api/v1/pix/payments").hasAuthority(SCOPE_PAYMENTS_WRITE)
                .requestMatchers("/error").permitAll()
                .anyRequest().denyAll())
            .oauth2ResourceServer(oauth -> oauth.jwt(Customizer.withDefaults()))
            .httpBasic(Customizer.withDefaults())
            // API stateless, sem cookies de sessão -> CSRF não se aplica.
            .csrf(AbstractHttpConfigurer::disable)
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .headers(h -> h
                .addHeaderWriter(new DelegatingRequestMatcherHeaderWriter(new NegatedRequestMatcher(DOCS),
                        new StaticHeadersWriter("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")))
                .addHeaderWriter(new DelegatingRequestMatcherHeaderWriter(DOCS,
                        new StaticHeadersWriter("Content-Security-Policy", "default-src 'none'; script-src 'self'; "
                                + "style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; "
                                + "frame-ancestors 'none'; form-action 'none'")))
                .httpStrictTransportSecurity(hsts -> hsts.includeSubDomains(true).maxAgeInSeconds(31536000)));
        return http.build();
    }

    /**
     * Usuário do Actuator (o Spring Boot não cria o usuário padrão quando há JwtDecoder).
     * Senha vem do Secret; guardada só em hash. Sem senha configurada, gera uma aleatória
     * que ninguém conhece: o Actuator fica fechado (fail closed).
     */
    @Bean
    org.springframework.security.core.userdetails.UserDetailsService actuatorUsers(
            @Value("${spring.security.user.name:actuator}") String name,
            @Value("${spring.security.user.password:}") String password) {
        String effective = password.isBlank() ? java.util.UUID.randomUUID().toString() : password;
        var encoder = org.springframework.security.crypto.factory.PasswordEncoderFactories.createDelegatingPasswordEncoder();
        return new org.springframework.security.provisioning.InMemoryUserDetailsManager(
                org.springframework.security.core.userdetails.User.withUsername(name)
                        .password(encoder.encode(effective)).roles("ACTUATOR").build());
    }

    /** Valida assinatura, validade (exp/nbf), emissor e audiência. */
    @Bean
    JwtDecoder jwtDecoder(@Value("${pix.security.jwt.public-key}") Resource publicKey,
                          @Value("${pix.security.jwt.issuer}") String issuer,
                          @Value("${pix.security.jwt.audience}") String audience,
                          @Value("${pix.security.mtls.enabled:false}") boolean mtlsEnabled) throws Exception {
        NimbusJwtDecoder decoder = NimbusJwtDecoder.withPublicKey(readPublicKey(publicKey)).build();
        OAuth2TokenValidator<Jwt> audienceValidator = jwt -> jwt.getAudience() != null && jwt.getAudience().contains(audience)
                ? OAuth2TokenValidatorResult.success()
                : OAuth2TokenValidatorResult.failure(new OAuth2Error("invalid_token", "audiência inválida", null));
        // Com mTLS, todo token precisa ser vinculado a um certificado (RFC 8705). O validador padrão
        // do Spring Security compara o cnf.x5t#S256 com o certificado da requisição.
        OAuth2TokenValidator<Jwt> boundValidator = jwt -> !mtlsEnabled
                || (jwt.getClaims().get("cnf") instanceof java.util.Map<?, ?> cnf && cnf.get("x5t#S256") instanceof String)
                ? OAuth2TokenValidatorResult.success()
                : OAuth2TokenValidatorResult.failure(new OAuth2Error("invalid_token", "token sem vínculo com certificado (cnf)", null));
        decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>(
                JwtValidators.createDefaultWithIssuer(issuer), audienceValidator, boundValidator));
        return decoder;
    }

    private static RSAPublicKey readPublicKey(Resource resource) throws IOException, java.security.GeneralSecurityException {
        try (InputStream in = resource.getInputStream()) {
            String pem = new String(in.readAllBytes(), StandardCharsets.US_ASCII)
                    .replaceAll("-----(BEGIN|END) PUBLIC KEY-----", "")
                    .replaceAll("\\s", "");
            byte[] der = Base64.getDecoder().decode(pem);
            return (RSAPublicKey) KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(der));
        }
    }
}
