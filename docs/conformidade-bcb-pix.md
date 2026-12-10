# Conformidade: Manual de Segurança do SFN, vol. II (Segurança do Pix)

Mapeamento entre os requisitos do **Manual de Segurança do SFN, Volume II, versão 6.01
(09/11/2026)**, publicado pelo Banco Central, e o que este repositório implementa. Cada linha
aponta o controle e a evidência que o comprova. A coluna "Situação" separa o que já está
implementado no laboratório do que entra no plano de 90 dias.

Outras normas usadas no plano: Resolução BCB nº 85/2021 (política de segurança cibernética e
contratação de nuvem), alterada pela Resolução BCB nº 538/2025; LGPD; Resolução CD/ANPD nº
15/2024 (comunicação de incidente). Na semana 1 do plano, Compliance valida este mapeamento
contra o texto vigente de cada norma.

O acervo de resposta a incidentes que a Resolução BCB nº 85/2021 pede (registro e análise de causa
e impacto, controle dos efeitos de incidentes relevantes, cenários usados nos testes de
continuidade) está em [`resposta-incidentes/`](resposta-incidentes/README.md).

## Seção 1.1 · Boas práticas em segurança cibernética

Prazos do manual: itens a, b, e, f, g até **07/02/2027**; itens c, d até **08/03/2027**. Os
dois prazos caem dentro dos 90 dias do plano.

| Item | Requisito (resumo) | Controle neste repositório | Situação |
|---|---|---|---|
| a | Separação total de homologação e produção, inclusive credenciais, certificados e tokens | Contas AWS separadas por OU (`infra/aws/terraform/org`), SCP de guarda; certificados e chaves por ambiente (`scripts/lab-secrets.sh` usa o prefixo `paynorte/lab/*`) | Lab: conta de workload isolada. Plano: contas hml/prod (dias 1–30) |
| b | Zero Trust, menor privilégio, múltiplas aprovações, MFA para privilegiados, revisão trimestral de acessos | Identity Center com permission sets por função e sessão curta em prod (`identity-center.tf`); `main` só aceita mudança por PR com 6 checks obrigatórios (ruleset, sem bypass); MFA na conta raiz; mTLS + token vinculado ao certificado | Lab: PR obrigatório, aprovações em 0 (repositório de uma pessoa). Plano: 2 aprovações via CODEOWNERS e revisão trimestral de acessos |
| c | Gestão de chaves e certificados com HSM ou solução equivalente | KMS com rotação para logs e ECR; certificados em Secrets Manager/ACM no laboratório | Plano: chaves de assinatura Pix em CloudHSM ou HSM do provedor de PKI (dias 31–60) |
| d | Monitoramento com SOC 24x7 e plano de resposta a incidentes | GuardDuty, Security Hub, alarmes do WAF, monitores Datadog, Falco (detecção em runtime no cluster), notebook de investigação e o acervo de resposta a incidentes (`docs/resposta-incidentes/`: plano, matriz de 6 cenários, playbooks PB-01 a PB-06) | Lab: detecção como código e playbooks. Plano: contratar/integrar SOC 24x7 |
| e | Governança, gestão de vulnerabilidades, pentest e simulações semestrais | Gates no pipeline (SCA, SAST, DAST, IaC), SLA por severidade (`SECURITY.md`), exercícios por cenário na matriz de `docs/resposta-incidentes/` | Implementado no pipeline. Plano: pentest externo |
| f | Riscos da cadeia de suprimentos | SBOM CycloneDX, imagem assinada (cosign) e puxada por digest, actions fixadas por SHA, versões com "quarentena" mínima | Implementado |
| g | Conscientização (phishing, engenharia social) | Fora do escopo técnico | Plano: campanha trimestral |

## Seção 2 · Comunicação segura

| Requisito | Controle | Evidência |
|---|---|---|
| TLS 1.2 ou superior com autenticação mútua | Perfil `mtls` da aplicação (TLS 1.3/1.2, certificado de cliente exigido em `/api/**`); ALB com mTLS em modo verify | `MtlsCertificateBoundTokenTests` (TLS real), `scripts/verify-k8s.sh` seção 6 |
| Suporte a ECDHE-RSA-AES-128-GCM-SHA256 | Suítes configuradas em `application-mtls.yaml`; política `ELBSecurityPolicy-TLS13-1-2-2021-06` no ALB | Teste `legacyTlsVersionsAreRefused`; verify: "TLS 1.1 recusado" |
| 2.1 · Lista de IPs autorizados | No laboratório a API não tem endpoint público (ALB interno, acesso pela VPC); no WAF, IP set de bloqueio e regras de origem | `infra/aws/terraform/lab/alb.tf`, `modules/waf` |

A conexão com a RSFN e os certificados ICP-Brasil exigidos para falar com o BC (seções 2 e 5)
são do ambiente de produção do participante. O laboratório usa uma CA própria apenas para
demonstrar o mecanismo.

## Seção 5.6 · Verificação de revogação

Plano (dias 31–60): CRL/OCSP no trust store do ALB e na aplicação; revogar o certificado do
cliente faz parte da contenção no runbook.

## Seção 6 · Implementação segura de aplicativos, APIs e outros sistemas

| Item | Requisito (resumo) | Controle | Evidência |
|---|---|---|---|
| caput | Prevenir ao menos o OWASP Top 10 e o OWASP API Security Top 10 | SAST (Semgrep), SCA (Trivy), DAST autenticado (OWASP ZAP), quality gate (SonarQube Cloud), regras gerenciadas do WAF | Jobs 3, 4, 7 e 8 do pipeline |
| 1 | Criptografia e autenticação forte do software cliente, por exemplo mTLS, contra robôs e man-in-the-middle | mTLS + token OAuth2 vinculado ao certificado (RFC 8705, `cnf.x5t#S256`): token roubado não funciona com outro certificado | Teste `stolenTokenUsedWithAnotherValidCertificateIsRejected`; verify: "token ROUBADO ... 401" |
| 4 | Segurança implementada majoritariamente no servidor | Autorização, limites e mascaramento na API; o cliente não decide nada | `SecurityConfig`, `LookupRateLimiter` |
| 5a | Não expor CPF completo, agência e conta a aplicativos | Resposta mascarada; auditoria guarda o hash da chave | Teste `keyLookupReturnsMaskedData` |
| 6a | Token bucket contra leitura de chaves, igual ou mais restritivo que o DICT | Balde de fichas por cliente; chave inexistente custa 3× | Teste `enumerationIsThrottledPerAuthenticatedClient` |
| 6b | Limitar requisições por software cliente | Limite por `client_id` autenticado (não por IP ou cabeçalho forjável) + rate limit por credencial no WAF | Mesmo teste + regra `rate-key-lookup-per-credential` |
| 7 | Consulta via site só com usuário logado e antiautomação | API exige credencial; WAF com alavanca contra clientes HTTP genéricos e ferramentas de ataque | `modules/waf` regras 5 e 6 |

## Seção 7 · Dados de auditoria

| Item | Requisito (resumo) | Controle |
|---|---|---|
| 7.1 | Registros em UTC, armazenados com acesso controlado, de preferência criptografados | Logs estruturados ECS com `@timestamp` em UTC; CloudWatch com KMS; CloudTrail em bucket com Object Lock |
| 7.1 | Guardar certificados (inclusive desativados), nunca chaves privadas | Plano: inventário de certificados no repositório de PKI; chaves privadas só no HSM/Secrets Manager |
| 7.4a | 2 anos para consultas de chave e transações das APIs do participante | Retenção de 731 dias nos logs do WAF e da VPC (`log_retention_days`); log de auditoria `pix.key.lookup` |
| 7.4b | 10 anos para registros de incidentes, varreduras e fraudes | Runbook: exportar a janela do incidente para bucket WORM (Object Lock) com retenção de 10 anos |
