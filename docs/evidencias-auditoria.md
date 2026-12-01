# Evidências para a auditoria regulatória

A auditoria vai pedir três coisas: **controle de acesso**, **rastreabilidade** e **gestão de
vulnerabilidades**. A regra que seguimos: *evidência gerada automaticamente pelo próprio
controle, guardada em local imutável e consultável sob demanda* — nada de print montado na
véspera.

Referências regulatórias usuais para uma instituição de pagamento: política de segurança
cibernética (Resolução BCB nº 85/2021), LGPD e o regulamento do Pix/DICT. O mapeamento
abaixo deve ser validado com Compliance (premissa).

## 1. Controle de acesso

| Controle | Evidência | Onde fica | Ligação com a demo (Parte 1) |
|---|---|---|---|
| Acesso humano só via SSO com MFA | Configuração do Identity Center; relatório de usuários/atribuições | IAM Identity Center, export mensal no bucket WORM | — |
| Nenhum usuário IAM com chave de longa duração | Regras Config `access-keys-rotated`, `iam-user-no-policies`, `iam-root-access-key-check` = COMPLIANT; IAM Credential Report | AWS Config (histórico), Security Hub | Pipeline usa OIDC (`ci-devsecops.yml`) — nenhum segredo AWS no GitHub |
| Menor privilégio e segregação dev/hml/prod | Permission sets versionados; SCPs | `infra/aws/terraform/identity-center.tf`, `infra/aws/terraform/org/` (histórico no Git) | — |
| Acesso a produção temporário e aprovado | Ticket de aprovação + evento `CreateAccountAssignment`/`AssumeRoleWithSAML` com duração de 1h | CloudTrail + ferramenta de aprovação | — |
| Mudança em produção só por pipeline | PR aprovado + execução do pipeline + sync do ArgoCD | GitHub (PR, checks), ArgoCD (histórico) | `k8s/argocd/application.yaml` (selfHeal desfaz alteração manual) |
| Actuator protegido | Teste automatizado `sensitiveActuatorEndpointsRequireAuthentication` em todo build | Relatório de teste (artefato do pipeline) | `PixApiSecurityTests` |

## 2. Rastreabilidade

| Pergunta do auditor | Resposta com evidência |
|---|---|
| Quem acessou produção e o que fez? | CloudTrail multi-região, com **validação de integridade** (`aws cloudtrail validate-logs`) e bucket com **Object Lock** |
| Quem aprovou esta versão que está em produção? | Imagem no ECR → tag `sha-<commit>` → commit → PR com aprovação → execução do pipeline (links cruzados) |
| A imagem em produção é a mesma que foi testada? | Assinatura **cosign** + digest imutável; política de admissão aceita só registries confiáveis |
| Quem consultou a chave Pix X? | Log de auditoria `AUDIT` da aplicação (`event=pix.key.lookup`, cliente, hash da chave, resultado) — sem PII |
| A configuração mudou fora do processo? | AWS Config (linha do tempo por recurso) + ArgoCD (drift) + alarmes CIS |

## 3. Gestão de vulnerabilidades

| Controle | Evidência | Ligação com a demo |
|---|---|---|
| Toda mudança passa por scan | Checks obrigatórios do PR (gitleaks, SCA, IaC, imagem) | **Demo 1:** PR com Log4Shell barrado |
| Política com SLA por severidade | `SECURITY.md` (Crítica 7d, Alta 30d) | Gate CRITICAL bloqueia; HIGH em relatório até o dia 60 |
| Inventário de componentes | SBOM CycloneDX por build (app + imagem), atestado via cosign | Artefatos `test-results-and-sbom` e `sbom-image` |
| Exceções controladas | `.trivyignore` com dono, motivo e expiração, aprovado por CODEOWNERS | Arquivo versionado |
| Imagens endurecidas | Gate "imagem não roda como root" + Kyverno em admissão | **Demo 2 e 3:** `docker inspect`, pod `bad-root-pod` recusado |
| Postura contínua em produção | Security Hub (FSBP + CIS), ECR scan on push, GuardDuty | Painel mensal com tendência |

## Pacote de evidências (o que entregar ao auditor)

1. Export do Security Hub e do AWS Config (conformidade por regra, últimos 90 dias).
2. Digest dos logs do CloudTrail + saída de `validate-logs` para o período.
3. Lista de usuários/grupos/permission sets do Identity Center e prova de MFA obrigatório.
4. Para uma amostra de releases: PR, aprovações, execução do pipeline, SBOM, assinatura e evento de deploy.
5. Indicadores de vulnerabilidade: abertas por severidade, tempo médio de correção, exceções vigentes.
6. Runbook de incidente da API Pix e registro do último exercício (tabletop).
