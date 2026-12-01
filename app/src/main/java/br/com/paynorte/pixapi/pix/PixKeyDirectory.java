package br.com.paynorte.pixapi.pix;

import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Component;

/**
 * Diretório de chaves em memória (simula o DICT). Dados 100% fictícios.
 * Retorna apenas dados mascarados: a API nunca devolve documento completo.
 */
@Component
public class PixKeyDirectory {

    public record Entry(String ownerName, String document, String ispb, String bank) {}

    private static final Map<String, Entry> KEYS = Map.of(
        "12345678909", new Entry("Maria da Silva Souza", "12345678909", "99999001", "PayNorte IP"),
        "maria.souza@example.com", new Entry("Maria da Silva Souza", "12345678909", "99999001", "PayNorte IP"),
        "+5585999990000", new Entry("Joao Pereira Lima", "98765432100", "99999001", "PayNorte IP"),
        "11222333000181", new Entry("Padaria Fortaleza LTDA", "11222333000181", "99999001", "PayNorte IP"),
        "7d9f0c2e-4b1a-4c3d-9e8f-0a1b2c3d4e5f", new Entry("Ana Beatriz Rocha", "11144477735", "99999001", "PayNorte IP")
    );

    public Optional<Entry> find(String key) {
        return Optional.ofNullable(KEYS.get(key));
    }
}
