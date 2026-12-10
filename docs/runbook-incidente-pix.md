# PB-01 · Runbook — bots e enumeração de chaves na API Pix

**Cenário C1** da [matriz de cenários](resposta-incidentes/README.md).

**Gatilhos:** alarmes do WAF (`*-rate-key-lookup-*`, `*-rate-global-ip`, `*-block-attack-tools-ua`,
`*-http-client-tools-ua`), monitores Datadog "[Pix] Enumeração de chaves por cliente" e
"[Pix] Tentativas sem certificado de cliente", pico de HTTP 404/429 na consulta de chaves,
achado GuardDuty, aviso do BCB/participante.

**Ferramenta de investigação:** duplicar o notebook Datadog "Investigação: enumeração de chaves
Pix (modelo)" (`observability/datadog/`) e preencher durante o incidente.

**Severidade inicial:** SEV-2 (vira SEV-1 se houver indício de vazamento de dados de chaves).

| Tempo | Ação | Responsável |
|---|---|---|
| 0–15 min | **Detectar e triar.** Abrir o painel do WAF; separar tráfego por IP, ASN, país, credencial (`authorization` é mascarado no log, usar o hash) e rótulos do Bot Control. Confirmar se é volume (flood) ou padrão de enumeração (muitos 404 por cliente). | Plantão SRE |
| 15–30 min | **Conter.** (a) IPs confirmados em `emergency_block_cidrs` (IP set do WAF); (b) automação com cliente HTTP genérico: `http_client_ua_action = "block"` — PR de uma linha, aplicado pelo pipeline (foi o bloqueio de User-Agent `curl` que estancou um ataque real desse tipo); (c) baixar temporariamente os `rate_limits`; (d) Bot Control de COUNT para BLOCK nas categorias confirmadas; (e) se a origem for credencial válida: **revogar o certificado de cliente e o `client_id`** — com token vinculado ao certificado (RFC 8705), revogar o certificado invalida o token roubado na hora. | SRE + Segurança |
| 30–60 min | **Comunicar.** Incident commander abre canal, registra linha do tempo. Se houver risco a dados de usuários: acionar DPO/Jurídico (LGPD) e Compliance (comunicação ao BCB conforme política). | IC + Compliance |
| 1–24 h | **Erradicar.** Ajustar regras definitivamente (Terraform via PR), revisar limites do balde de fichas da aplicação, checar se houve consulta bem-sucedida em massa (logs `AUDIT` com `outcome=FOUND`). | Segurança + Time Pix |
| 0–24 h | **Preservar evidências.** Exportar logs do WAF, da aplicação e do CloudTrail da janela do incidente para bucket WORM (Object Lock) com retenção de **10 anos** (Manual de Segurança do SFN, vol. II, 7.4b). | Segurança |
| D+5 | **Aprender.** Post-mortem sem culpa; ação corretiva com dono e prazo; atualizar este runbook. | IC |

## Consultas úteis (CloudWatch Logs Insights)

Top IPs bloqueados nos últimos 30 min:

```
fields @timestamp, httpRequest.clientIp, terminatingRuleId
| filter action = "BLOCK"
| stats count() as bloqueios by httpRequest.clientIp, terminatingRuleId
| sort bloqueios desc | limit 20
```

Clientes com mais consultas a chaves inexistentes (log de auditoria da aplicação):

```
fields @timestamp, client_id, outcome
| filter event = "pix.key.lookup" and outcome = "NOT_FOUND"
| stats count() as misses by client_id
| sort misses desc | limit 20
```

## Exercício

Tabletop trimestral com este cenário; o registro do exercício é evidência para a auditoria.
