# PB-03 · Vulnerabilidade crítica explorável em produção

**Cenário C3.** CVE crítica com exploração ativa em componente que está em produção (exemplo
clássico: Log4Shell, CVE-2021-44228).

**Gatilhos:** alerta de fornecedor ou CISA KEV; Inspector/Trivy no registry; SBOM aponta o
componente; tentativas de exploração no WAF (`KnownBadInputs`).

**Severidade inicial:** SEV1 se o serviço afetado for exposto (API Pix, gateway); SEV2 nos demais.

| Tempo | Ação |
|---|---|
| 0–1 h | **Saber onde está.** Consultar os SBOMs CycloneDX de cada imagem em produção (artefatos do pipeline); listar serviços e versões afetadas |
| 1–2 h | **Mitigar na borda sem deploy.** Regra do WAF para o padrão de exploração (ex.: `${jndi:`), em BLOCK; NetworkPolicy de saída restrita reduz o impacto (sem callback externo) |
| 2–24 h | **Corrigir.** Gate do pipeline já barra a versão vulnerável em código novo; PR de plataforma com a versão corrigida; deploy por canary com rollback automático, começando pela onda 1 (API Pix e expostos) |
| 24–72 h | **Verificar exploração passada.** Logs do WAF e da aplicação desde a publicação da CVE; GuardDuty e Falco por processo ou conexão anômala no período |
| D+5 | Post-mortem: tempo entre aviso e correção (KPI); exceções que atrasaram |

**Evidências a guardar:** lista de serviços afetados (SBOM), regra do WAF aplicada, PRs de correção,
execução do pipeline com o gate verde, consulta de exploração passada.

**Encerramento:** nenhuma imagem em produção com a versão vulnerável (scan do registry), regra
temporária do WAF revisada.

**Exercício:** o PR `demo/log4shell` deste repositório é o drill: o gate barra a dependência e a
imagem nem é construída.
