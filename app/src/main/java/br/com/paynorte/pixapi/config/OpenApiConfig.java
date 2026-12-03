package br.com.paynorte.pixapi.config;

import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Contrato OpenAPI da API Pix. A documentação (Swagger UI) é servida só na porta de gestão,
 * que não é publicada no Service, e exige a credencial do Actuator. Somente leitura: o
 * "Try it out" fica desligado para a documentação não virar console de ataque.
 */
@Configuration
public class OpenApiConfig {

    @Bean
    OpenAPI pixOpenApi() {
        return new OpenAPI()
                .info(new Info()
                        .title("PayNorte - API de consulta de chaves Pix")
                        .version("v1")
                        .description("Acesso somente com mTLS (certificado emitido pela PayNorte) e token OAuth2 "
                                + "client credentials vinculado ao certificado (RFC 8705)."))
                .components(new Components()
                        .addSecuritySchemes("mtls", new SecurityScheme().type(SecurityScheme.Type.MUTUALTLS)
                                .description("Certificado de cliente emitido pela CA da PayNorte"))
                        .addSecuritySchemes("bearer", new SecurityScheme().type(SecurityScheme.Type.HTTP)
                                .scheme("bearer").bearerFormat("JWT")
                                .description("JWT RS256, escopo pix.keys.read, claim cnf.x5t#S256")))
                .addSecurityItem(new SecurityRequirement().addList("mtls").addList("bearer"));
    }
}
