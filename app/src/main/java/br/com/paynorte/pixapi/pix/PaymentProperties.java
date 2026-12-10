package br.com.paynorte.pixapi.pix;

import java.math.BigDecimal;
import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Limites do pagamento Pix (simulação do SPI). Valores de laboratório, no espírito das regras do
 * Banco Central: limite menor no período noturno e análise antifraude acima de um valor.
 *
 * @param maxAmount        valor máximo por transação
 * @param nightMaxAmount   valor máximo por transação no período noturno
 * @param nightStartHour   início do período noturno (hora local)
 * @param nightEndHour     fim do período noturno (hora local)
 * @param reviewThreshold  a partir deste valor o pagamento fica retido para análise antifraude
 * @param zone             fuso usado para o período noturno
 */
@ConfigurationProperties(prefix = "pix.payments")
public record PaymentProperties(BigDecimal maxAmount, BigDecimal nightMaxAmount, int nightStartHour,
                                int nightEndHour, BigDecimal reviewThreshold, String zone) {

    public PaymentProperties {
        if (maxAmount == null) maxAmount = new BigDecimal("50000.00");
        if (nightMaxAmount == null) nightMaxAmount = new BigDecimal("1000.00");
        if (nightStartHour <= 0) nightStartHour = 20;
        if (nightEndHour <= 0) nightEndHour = 6;
        if (reviewThreshold == null) reviewThreshold = new BigDecimal("10000.00");
        if (zone == null || zone.isBlank()) zone = "America/Sao_Paulo";
    }
}
