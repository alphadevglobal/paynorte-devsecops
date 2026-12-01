package br.com.paynorte.pixapi.pix;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Parâmetros do balde de fichas (token bucket) por cliente, no espírito da política
 * de limitação de consultas do DICT: consulta a chave inexistente custa mais caro,
 * porque é o sinal típico de enumeração.
 *
 * @param capacity       fichas máximas por cliente
 * @param refillPerMinute fichas repostas por minuto
 * @param hitCost        custo de uma consulta que encontrou a chave
 * @param missCost       custo de uma consulta a chave inexistente
 */
@ConfigurationProperties(prefix = "pix.anti-enumeration")
public record AntiEnumerationProperties(int capacity, int refillPerMinute, int hitCost, int missCost) {

    public AntiEnumerationProperties {
        if (capacity <= 0) capacity = 20;
        if (refillPerMinute <= 0) refillPerMinute = 20;
        if (hitCost <= 0) hitCost = 1;
        if (missCost <= 0) missCost = 3;
    }
}
