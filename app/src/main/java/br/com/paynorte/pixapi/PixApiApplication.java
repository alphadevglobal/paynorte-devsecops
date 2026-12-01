package br.com.paynorte.pixapi;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

@SpringBootApplication
@ConfigurationPropertiesScan
public class PixApiApplication {

    public static void main(String[] args) {
        SpringApplication.run(PixApiApplication.class, args);
    }
}
