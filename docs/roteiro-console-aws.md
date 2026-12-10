# Tour pelo console da AWS (mostrar o que o Terraform criou)

Tudo foi criado por Terraform; o console serve para mostrar o mesmo resultado pela interface. Região
**São Paulo (sa-east-1)** em todos os links: se o console abrir em outra região, a lista aparece
vazia (o WAF mostra "Nenhum recurso" em Ohio, por exemplo): troque para **América do Sul (São Paulo)**
no seletor do canto superior direito. Os links não carregam ID de conta; entre antes na conta indicada.

**Várias sessões no navegador:** com o console em modo multissessão, o link abre antes a tela
"Choose your AWS session / AWS sign-ins (n/5)". Escolha a sessão da conta de workload (papel
`AccountFullAccessRole`) e o console segue para a página do link. O WAF tem endereço global
(`console.aws.amazon.com/wafv2/…?region=sa-east-1`); o subdomínio regional não existe para ele.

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

## Inventário: cada recurso do laboratório no console

Mesmos recursos que a CLI lista (`aws resourcegroupstaggingapi get-resources --tag-filters
Key=Project,Values=paynorte-devsecops`), conta de workload, região São Paulo. Os filtros são por nome,
então os links continuam valendo se o laboratório for recriado.

| Recurso | Link | O que apontar |
|---|---|---|
| Tudo de uma vez (por tag) | https://sa-east-1.console.aws.amazon.com/resource-groups/tag-editor/find-resources?region=sa-east-1 | Tag Editor: regiões = sa-east-1, tipos = All supported, tag `Project` = `paynorte-devsecops` |
| EC2 t3.medium (nó k3s) | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#Instances:search=paynorte | Sem IP de entrada; aba Security: só o ALB alcança as portas do cluster |
| ALB interno e ALB público | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#LoadBalancers:search=paynorte-lab | `paynorte-lab-pix` (internal, mTLS verify) e `paynorte-lab-pix-publico` (internet-facing); aba Listeners |
| Target groups | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#TargetGroups:search=paynorte-lab | Alvos saudáveis (health check na porta 30081) |
| Trust store | https://sa-east-1.console.aws.amazon.com/ec2/home?region=sa-east-1#TrustStores: | `paynorte-lab-clients`: CA PayNorte que assina os certificados dos PSPs |
| WAF: Web ACLs | https://console.aws.amazon.com/wafv2/homev2/web-acls?region=sa-east-1 | `paynorte-lab-pix-api` e `paynorte-lab-pix-api-publica`: regras e Sampled requests |
| WAF: IP sets | https://console.aws.amazon.com/wafv2/homev2/ip-sets?region=sa-east-1 | `*-emergency-block`: preencher é a contenção do runbook |
| WAF: regex sets | https://console.aws.amazon.com/wafv2/homev2/regex-pattern-sets?region=sa-east-1 | `*-key-lookup-path` (formatos de chave), `*-attack-tools-ua`, `*-http-client-ua` |
| Alarmes do CloudWatch | https://sa-east-1.console.aws.amazon.com/cloudwatch/home?region=sa-east-1#alarmsV2: | Um por regra própria do WAF, nas duas Web ACLs |
| Grupos de log | https://sa-east-1.console.aws.amazon.com/cloudwatch/home?region=sa-east-1#logsV2:log-groups | Logs dos dois WAFs, VPC flow logs e Lambda do forwarder |
| Chaves KMS | https://sa-east-1.console.aws.amazon.com/kms/home?region=sa-east-1#/kms/keys | Chaves gerenciadas pelo cliente, com rotação anual |
| Segredos | https://sa-east-1.console.aws.amazon.com/secretsmanager/listsecrets?region=sa-east-1 | TLS, JWT e Actuator da API e chaves do Datadog; **não** abrir o valor |
| ECR | https://sa-east-1.console.aws.amazon.com/ecr/private-registry/repositories?region=sa-east-1 | `paynorte/pix-api`: tags imutáveis, scan on push, KMS |
| AWS Backup: pontos de restauração | https://sa-east-1.console.aws.amazon.com/backup/home?region=sa-east-1#/backupvaults/details/paynorte-lab | Cofre `paynorte-lab`: um ponto por dia; plano `paynorte-lab-diario` em Backup plans |
| Lambda do forwarder do Datadog | https://sa-east-1.console.aws.amazon.com/lambda/home?region=sa-east-1#/functions?fo=and&o0=%3A&v0=datadog-forwarder | Gatilhos: os grupos de log do WAF e da VPC |
| Pilha CloudFormation do forwarder | https://sa-east-1.console.aws.amazon.com/cloudformation/home?region=sa-east-1#/stacks?filteringText=datadog-forwarder | Instalada por Terraform; outputs com o ARN do forwarder |
| VPC e flow log | https://sa-east-1.console.aws.amazon.com/vpcconsole/home?region=sa-east-1#vpcs:search=paynorte-lab | VPC `paynorte-lab`; aba Flow logs para `/paynorte/lab/vpc-flow-logs` |
| Custo por serviço | https://us-east-1.console.aws.amazon.com/costmanagement/home#/cost-explorer | Agrupar por Service, últimos 30 dias |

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
