# Tour pelo console da AWS (mostrar o que o Terraform criou)

Tudo foi criado por Terraform; o console serve para mostrar o mesmo resultado pela interface. Região
**São Paulo (sa-east-1)** em todos os links: se o console abrir em outra região, a lista aparece
vazia. Os links não carregam ID de conta; entre antes na conta indicada.

**Cuidados ao compartilhar a tela:** não clicar em "Retrieve secret value" no Secrets Manager; não
abrir chaves de acesso; o ID da conta aparece no canto superior direito (conta de laboratório,
destruída após a avaliação).

## Conta de workload (laboratório)

| # | Mostrar | Link | O que apontar |
|---|---|---|---|
| 1 | WAF da API Pix | https://console.aws.amazon.com/wafv2/homev2/web-acls?region=sa-east-1 | Web ACL `paynorte-lab-pix-api`: ordem das regras, regras próprias, alavanca de User-Agent em BLOCK, aba *Sampled requests* com o curl bloqueado |
| 1b | Rota pública e WAF próprio | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#LoadBalancers: | ALB `paynorte-lab-pix-publico` (internet-facing) com a Web ACL `paynorte-lab-pix-api-publica`: aba *Sampled requests* com os ataques do GoTestWAF (`docs/teste-waf-gotestwaf.md`) |
| 2 | IP set de emergência e padrões | https://console.aws.amazon.com/wafv2/homev2/ip-sets?region=sa-east-1 | IP set vazio no dia a dia; preencher é a contenção do runbook |
| 3 | Logs do WAF | https://sa-east-1.console.aws.amazon.com/cloudwatch/home?region=sa-east-1#logsV2:log-groups/log-group/aws-waf-logs-paynorte-lab-pix-api | Retenção de 731 dias (Manual 7.4a), header Authorization mascarado |
| 4 | ALB com mTLS | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#LoadBalancers: | ALB **interno**, listener 443 com mTLS em modo *verify*, política TLS 1.2+ |
| 5 | Trust store (CA dos clientes) | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#TrustStores: | CA PayNorte em bucket com KMS |
| 6 | Backup | https://sa-east-1.console.aws.amazon.com/backup/home?region=sa-east-1#/backupplan | Plano diário, cofre com KMS, recovery points (ver `docs/backup-continuidade.md`) |
| 7 | IAM sem chave | https://console.aws.amazon.com/iam/home#/roles | Papel do GitHub Actions confiando no OIDC (sem access key); política `paynorte-lab-tunnel` |
| 8 | Túneis registrados | https://sa-east-1.console.aws.amazon.com/systems-manager/session-manager?region=sa-east-1 | Aba *Session history*: cada túnel com usuário e horário |
| 9 | Registro de imagens | https://sa-east-1.console.aws.amazon.com/ecr/private-registry/repositories?region=sa-east-1 | Tags imutáveis, scan on push, KMS |

## Conta de gerenciamento (organização)

| # | Mostrar | Link | O que apontar |
|---|---|---|---|
| 10 | Guardrails (SCP) | https://console.aws.amazon.com/organizations/v2/home/policies/service-control-policy | SCP de região e proteção da trilha, anexada por OU |
| 11 | Trilha da organização | https://sa-east-1.console.aws.amazon.com/cloudtrail/home?region=sa-east-1#/trails | Trilha multi-região com validação de integridade |
| 12 | Conformidade contínua | https://sa-east-1.console.aws.amazon.com/config/home?region=sa-east-1#/rules | Regras do Config (raiz com MFA, sem chave de usuário) |
| 13 | Postura | https://sa-east-1.console.aws.amazon.com/securityhub/home?region=sa-east-1#/summary | FSBP e CIS, pontuação e achados |
| 14 | Ameaças | https://sa-east-1.console.aws.amazon.com/guardduty/home?region=sa-east-1#/findings | Detector ativo; achados chegam ao Security Hub |

**Identity Center (SSO):** modelado em `infra/aws/terraform/identity-center.tf` (permission sets por
função, sessão de 1 h em produção); a ativação é tarefa dos dias 1–30. **Shield Advanced:** não
assinado no laboratório (custo fixo mensal alto); Shield Standard já protege o ALB, e a assinatura
entra na decisão de produção.
