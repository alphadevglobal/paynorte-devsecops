package br.com.paynorte.pixapi.pix;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;
import org.springframework.stereotype.Component;

/**
 * Balde de fichas por cliente para a consulta de chaves.
 *
 * O WAF segura volume (requisições por IP/por cliente). Ele não sabe se a chave
 * consultada existe. Este limitador fica na aplicação e pune o padrão de
 * enumeração: muitas consultas a chaves inexistentes esvaziam o balde mais rápido.
 *
 * Em produção o estado ficaria num Redis/ElastiCache compartilhado entre réplicas;
 * aqui é em memória para a demonstração.
 */
@Component
public class LookupRateLimiter {

    private static final int MAX_TRACKED_CLIENTS = 100_000;

    private final AntiEnumerationProperties props;
    private final ConcurrentHashMap<String, Bucket> buckets = new ConcurrentHashMap<>();

    public LookupRateLimiter(AntiEnumerationProperties props) {
        this.props = props;
    }

    /** @return 0 se pode consultar; senão, segundos até poder tentar de novo. */
    public long secondsUntilAllowed(String clientId) {
        return bucketFor(clientId).secondsUntil(props.hitCost());
    }

    public void charge(String clientId, boolean found) {
        bucketFor(clientId).take(found ? props.hitCost() : props.missCost());
    }

    private Bucket bucketFor(String clientId) {
        if (buckets.size() > MAX_TRACKED_CLIENTS) {
            buckets.clear(); // proteção simples contra exaustão de memória
        }
        return buckets.computeIfAbsent(clientId, id -> new Bucket(props.capacity()));
    }

    private final class Bucket {
        private double tokens;
        private long lastRefill = System.nanoTime();

        Bucket(int capacity) {
            this.tokens = capacity;
        }

        synchronized long secondsUntil(int cost) {
            refill();
            if (tokens >= cost) {
                return 0;
            }
            double perSecond = props.refillPerMinute() / 60.0;
            return (long) Math.ceil((cost - tokens) / perSecond);
        }

        synchronized void take(int cost) {
            refill();
            tokens = Math.max(tokens - cost, -props.capacity());
        }

        private void refill() {
            long now = System.nanoTime();
            double elapsedSec = (now - lastRefill) / (double) TimeUnit.SECONDS.toNanos(1);
            tokens = Math.min(props.capacity(), tokens + elapsedSec * props.refillPerMinute() / 60.0);
            lastRefill = now;
        }
    }
}
