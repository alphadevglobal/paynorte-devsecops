package br.com.paynorte.pixapi.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

/**
 * Corrige o problema 4 do case: Actuator exposto sem autenticação.
 *
 * - Health (liveness/readiness) é público: o kubelet precisa dele e ele não expõe detalhes.
 * - Qualquer outro endpoint do Actuator exige usuário com papel ACTUATOR
 *   (credencial injetada via Secret do Kubernetes, nunca versionada).
 * - Além disso o Actuator roda numa porta separada (8081) que não é publicada
 *   no Service/Ingress e é restrita por NetworkPolicy.
 * - A API de demonstração é aberta; em produção ela fica atrás de mTLS + OAuth2
 *   (client credentials), WAF e rate limit — ver docs/.
 */
@Configuration
public class SecurityConfig {

    @Bean
    SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
            .authorizeHttpRequests(auth -> auth
                .requestMatchers("/actuator/health", "/actuator/health/**").permitAll()
                .requestMatchers("/actuator/**").hasRole("ACTUATOR")
                .requestMatchers("/api/**").permitAll()
                .requestMatchers("/error").permitAll()
                .anyRequest().denyAll())
            .httpBasic(Customizer.withDefaults())
            // API stateless, sem cookies de sessão -> CSRF não se aplica.
            .csrf(AbstractHttpConfigurer::disable)
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .headers(h -> h
                .contentSecurityPolicy(csp -> csp.policyDirectives("default-src 'none'; frame-ancestors 'none'"))
                .httpStrictTransportSecurity(hsts -> hsts.includeSubDomains(true).maxAgeInSeconds(31536000)));
        return http.build();
    }
}
