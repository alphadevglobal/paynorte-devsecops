package br.com.paynorte.pixapi.pix;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

/** Regras de limite e de análise antifraude do pagamento, isoladas para teste com relógio fixo. */
@Component
public class PaymentPolicy {

    public enum Decision { APPROVED, HELD_FOR_REVIEW, LIMIT_EXCEEDED, NIGHT_LIMIT_EXCEEDED }

    private final PaymentProperties props;
    private final Clock clock;

    @Autowired
    public PaymentPolicy(PaymentProperties props) {
        this(props, Clock.systemUTC());
    }

    PaymentPolicy(PaymentProperties props, Clock clock) {
        this.props = props;
        this.clock = clock;
    }

    public Decision decide(BigDecimal amount) {
        if (amount.compareTo(props.maxAmount()) > 0) {
            return Decision.LIMIT_EXCEEDED;
        }
        if (isNight() && amount.compareTo(props.nightMaxAmount()) > 0) {
            return Decision.NIGHT_LIMIT_EXCEEDED;
        }
        if (amount.compareTo(props.reviewThreshold()) >= 0) {
            return Decision.HELD_FOR_REVIEW;
        }
        return Decision.APPROVED;
    }

    boolean isNight() {
        int hour = ZonedDateTime.now(clock.withZone(ZoneId.of(props.zone()))).getHour();
        return hour >= props.nightStartHour() || hour < props.nightEndHour();
    }
}
