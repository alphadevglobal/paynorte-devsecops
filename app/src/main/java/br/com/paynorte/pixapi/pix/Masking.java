package br.com.paynorte.pixapi.pix;

/** Mascaramento de dados pessoais (LGPD): a consulta nunca devolve o dado completo. */
final class Masking {

    private Masking() {}

    static String document(String doc) {
        if (doc.length() == 11) { // CPF: ***.456.789-**
            return "***." + doc.substring(3, 6) + "." + doc.substring(6, 9) + "-**";
        }
        return doc; // CNPJ é dado público de PJ
    }

    static String name(String fullName) {
        String[] parts = fullName.trim().split("\\s+");
        StringBuilder sb = new StringBuilder(parts[0]);
        for (int i = 1; i < parts.length; i++) {
            sb.append(' ').append(parts[i].charAt(0)).append("***");
        }
        return sb.toString();
    }

    static String key(PixKeyType type, String key) {
        return switch (type) {
            case CPF -> document(key);
            case EMAIL -> key.substring(0, Math.min(2, key.indexOf('@'))) + "***" + key.substring(key.indexOf('@'));
            case PHONE -> key.substring(0, 6) + "****" + key.substring(key.length() - 4);
            case CNPJ, EVP -> key;
        };
    }
}
