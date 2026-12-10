package br.com.paynorte.pixapi.pix;

import static org.assertj.core.api.Assertions.assertThat;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

class PaymentPolicyTests {

    private static final PaymentProperties DEFAULTS = new PaymentProperties(null, null, 0, 0, null, null);

    /** 15:00 em São Paulo (18:00 UTC) e 23:00 em São Paulo (02:00 UTC do dia seguinte). */
    private static final Clock AFTERNOON = Clock.fixed(Instant.parse("2026-12-10T18:00:00Z"), ZoneOffset.UTC);
    private static final Clock NIGHT = Clock.fixed(Instant.parse("2026-12-11T02:00:00Z"), ZoneOffset.UTC);

    @Test
    void daytimeLimits() {
        PaymentPolicy p = new PaymentPolicy(DEFAULTS, AFTERNOON);
        assertThat(p.decide(new BigDecimal("999.99"))).isEqualTo(PaymentPolicy.Decision.APPROVED);
        assertThat(p.decide(new BigDecimal("5000.00"))).isEqualTo(PaymentPolicy.Decision.APPROVED);
        assertThat(p.decide(new BigDecimal("10000.00"))).isEqualTo(PaymentPolicy.Decision.HELD_FOR_REVIEW);
        assertThat(p.decide(new BigDecimal("50000.01"))).isEqualTo(PaymentPolicy.Decision.LIMIT_EXCEEDED);
    }

    @Test
    void nightLimitIsLower() {
        PaymentPolicy p = new PaymentPolicy(DEFAULTS, NIGHT);
        assertThat(p.isNight()).isTrue();
        assertThat(p.decide(new BigDecimal("1000.00"))).isEqualTo(PaymentPolicy.Decision.APPROVED);
        assertThat(p.decide(new BigDecimal("1000.01"))).isEqualTo(PaymentPolicy.Decision.NIGHT_LIMIT_EXCEEDED);
    }
}
