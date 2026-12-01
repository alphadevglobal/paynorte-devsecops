# Runbook — bots e enumeração de chaves na API Pix

**Gatilhos:** alarmes `paynorte-waf-rate-key-lookup-*`, `paynorte-waf-rate-global-ip`, pico de
HTTP 404/429 na consulta de chaves, achado GuardDuty, aviso do BCB/participante.

**Severidade inicial:** SEV-2 (vira SEV-1 se houver indício de vazamento de dados de chaves).

| Tempo | Ação | Responsável |
|---|---|---|
| 0–15 min | **Detectar e triar.** Abrir o painel do WAF; separar tráfego por IP, ASN, país, credencial (`authorization` é mascarado no log, usar o hash) e rótulos do Bot Control. Confirmar se é volume (flood) ou padrão de enumeração (muitos 404 por cliente). | Plantão SRE |
| 15–30 min | **Conter.** (a) Bloquear IPs/ASNs no IP set de bloqueio; (b) baixar temporariamente o limite da regra `rate-key-lookup-*`; (c) passar Bot Control de COUNT para BLOCK nas categorias confirmadas; (d) se a origem for uma credencial válida, **revogar/suspender o client** no autorizador. | SRE + Segurança |
| 30–60 min | **Comunicar.** Incident commander abre canal, registra linha do tempo. Se houver risco a dados de usuários: acionar DPO/Jurídico (LGPD) e Compliance (comunicação ao BCB conforme política). | IC + Compliance |
| 1–24 h | **Erradicar.** Ajustar regras definitivamente (Terraform via PR), revisar limites do balde de fichas da aplicação, checar se houve consulta bem-sucedida em massa (logs `AUDIT` com `outcome=FOUND`). | Segurança + Time Pix |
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
