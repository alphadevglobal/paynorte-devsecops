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
import org.springframework.security.web.SecurityFilterChain;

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
 * os PSPs usam), com emissor, audiência e validade conferidos, e o escopo pix.keys.read.
 * Em produção a chave pública vem do provedor de identidade (JWKS); no laboratório, de
 * um par de chaves gerado fora do Git (scripts/jwt-dev-keys.sh).
 *
 * Actuator: health público (kubelet), demais endpoints com usuário ACTUATOR (Secret),
 * em porta separada não publicada e restrita por NetworkPolicy.
 */
@Configuration
public class SecurityConfig {

    public static final String SCOPE_KEYS_READ = "SCOPE_pix.keys.read";

    @Bean
    SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
            .authorizeHttpRequests(auth -> auth
                .requestMatchers("/actuator/health", "/actuator/health/**").permitAll()
                .requestMatchers("/actuator/**").hasRole("ACTUATOR")
                .requestMatchers(HttpMethod.GET, "/api/v1/pix/keys/**").hasAuthority(SCOPE_KEYS_READ)
                .requestMatchers("/error").permitAll()
                .anyRequest().denyAll())
            .oauth2ResourceServer(oauth -> oauth.jwt(Customizer.withDefaults()))
            .httpBasic(Customizer.withDefaults())
            // API stateless, sem cookies de sessão -> CSRF não se aplica.
            .csrf(AbstractHttpConfigurer::disable)
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .headers(h -> h
                .contentSecurityPolicy(csp -> csp.policyDirectives("default-src 'none'; frame-ancestors 'none'"))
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
                          @Value("${pix.security.jwt.audience}") String audience) throws Exception {
        NimbusJwtDecoder decoder = NimbusJwtDecoder.withPublicKey(readPublicKey(publicKey)).build();
        OAuth2TokenValidator<Jwt> audienceValidator = jwt -> jwt.getAudience() != null && jwt.getAudience().contains(audience)
                ? OAuth2TokenValidatorResult.success()
                : OAuth2TokenValidatorResult.failure(new OAuth2Error("invalid_token", "audiência inválida", null));
        decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>(
                JwtValidators.createDefaultWithIssuer(issuer), audienceValidator));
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
