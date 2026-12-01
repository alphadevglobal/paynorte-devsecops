# Política de segurança

## Reportar vulnerabilidade
Não abra issue pública. Envie para o time de segurança (canal privado definido pela organização).

## SLA de correção (gestão de vulnerabilidades)
| Severidade | Prazo para corrigir em produção | Gate no pipeline |
|---|---|---|
| Crítica (com correção disponível) | 7 dias | **Bloqueia** desde o dia 1 |
| Alta | 30 dias | Relatório → bloqueia a partir do dia 60 |
| Média | 90 dias | Relatório |
| Baixa | Melhor esforço | Relatório |

## Exceções
Exceções são registradas em `.trivyignore` com justificativa, dono e data de expiração,
aprovadas pelo time de segurança via PR (o CODEOWNERS garante a revisão).
