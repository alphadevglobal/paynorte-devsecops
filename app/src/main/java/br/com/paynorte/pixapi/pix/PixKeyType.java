package br.com.paynorte.pixapi.pix;

import java.util.Optional;
import java.util.regex.Pattern;

/** Tipos de chave Pix e validação de formato (rejeita lixo antes de qualquer consulta). */
public enum PixKeyType {
    CPF("^\\d{11}$"),
    CNPJ("^\\d{14}$"),
    PHONE("^\\+55\\d{10,11}$"),
    EMAIL("^[A-Za-z0-9._%+-]{1,64}@[A-Za-z0-9.-]{1,185}\\.[A-Za-z]{2,10}$"),
    EVP("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$");

    private final Pattern pattern;

    PixKeyType(String regex) {
        this.pattern = Pattern.compile(regex);
    }

    public static Optional<PixKeyType> detect(String key) {
        if (key == null || key.length() > 77) {
            return Optional.empty();
        }
        for (PixKeyType type : values()) {
            if (type.pattern.matcher(key).matches()) {
                return Optional.of(type);
            }
        }
        return Optional.empty();
    }
}
