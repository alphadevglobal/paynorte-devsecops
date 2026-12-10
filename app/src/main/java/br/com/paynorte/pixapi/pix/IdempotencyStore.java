package br.com.paynorte.pixapi.pix;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Component;

/**
 * Idempotência do pagamento: o mesmo cliente repetindo a mesma Idempotency-Key recebe a mesma
 * resposta, sem pagar duas vezes (retentativa de rede não vira pagamento em dobro).
 * Em memória e limitado (laboratório); em produção fica em banco com TTL.
 */
@Component
public class IdempotencyStore {

    private static final int MAX_ENTRIES = 10_000;

    public record Stored(String requestFingerprint, int status, Object body) {}

    private final Map<String, Stored> entries = new LinkedHashMap<>(256, 0.75f, false) {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, Stored> eldest) {
            return size() > MAX_ENTRIES;
        }
    };

    public synchronized Optional<Stored> find(String clientId, String idempotencyKey) {
        return Optional.ofNullable(entries.get(clientId + "|" + idempotencyKey));
    }

    public synchronized void save(String clientId, String idempotencyKey, Stored stored) {
        entries.put(clientId + "|" + idempotencyKey, stored);
    }
}
