# Plano de 90 dias — PayNorte DevSecOps

> Gerado de `presentation/build/plano.json` (mesma fonte da planilha e da apresentação).

## Premissas

- ~30 microsserviços (maioria Java/Spring Boot), 4–5 squads, ~25 desenvolvedores; ArgoCD já em uso
- Um especialista DevSecOps (eu) com apoio de ~1 SRE/plataforma a 50%; diretor da área como patrocinador
- Hoje existe uma única conta AWS de produção; AWS Organizations ainda não está habilitado
- O Bitbucket continua como SCM; a demo usa GitHub Actions, mas os gates são CLIs portáveis (Trivy, gitleaks, Kyverno, Semgrep) e o Bitbucket Pipelines suporta OIDC com a AWS
- Existe IdP corporativo (Entra ID ou Google Workspace) para federar o IAM Identity Center
- A API Pix é exposta por ALB; clientes (PSPs/empresas) se autenticam com mTLS/OAuth2
- Há orçamento para serviços nativos AWS de segurança; valores a validar no AWS Pricing Calculator
- A auditoria cobre controles de acesso, rastreabilidade e gestão de vulnerabilidades; requisitos detalhados serão confirmados com Compliance (referência: Resolução BCB nº 85/2021)

## Primeira semana — o que e por quê

| Quando | Ação | Por quê |
|---|---|---|
| D1 | Kick-off; acessos; aprovação de orçamento e de 20% de capacidade | Sem patrocínio e sem capacidade o plano vira lista de desejos |
| D1–D2 | Ligar CloudTrail, Config, GuardDuty e Security Hub | Barato, não afeta devs e a auditoria vai olhar para trás: o histórico precisa começar já |
| D2–D3 | Varrer segredos em todos os repos e rotacionar os expostos | Segredo vazado é o caminho mais curto para um incidente; rotação não depende de ninguém mudar o jeito de trabalhar |
| D3 | Credential report: MFA obrigatório e desativar chaves ociosas | Reduz o raio de um vazamento de chave admin sem travar quem usa a chave hoje |
| D3–D4 | WAF na API Pix em COUNT + bloquear /actuator na borda | Visibilidade do ataque em 48h sem risco de bloquear cliente; o Actuator fecha sem deploy |
| D5 | Pipeline: gitleaks + Trivy em modo relatório em todos os repos | Mede o tamanho do problema antes de bloquear — base para priorizar as ondas |
| D5–D7 | Rate limit e reputação de IP em BLOCK; diagnóstico apresentado à diretoria | Com 3–4 dias de dados os limites são calibrados no tráfego real |

## Cronograma por fase

### Fase 1 (D1–D30) — Visibilidade e contenção

_Saber onde estamos, conter a API Pix e bloquear o crítico em código novo_

| # | Frente | Tarefa | Semanas | Dono | Entrega | Depende de |
|---|---|---|---|---|---|---|
| 1 | Pessoas e governança | Kick-off com diretoria e tech leads; canal #devsecops; aprovação de orçamento e de 20% de capacidade | S1–S1 | DevSecOps + Diretor | Plano e orçamento aprovados | D1, D7 |
| 2 | Pipeline e supply chain | Varrer segredos no histórico de todos os repositórios (gitleaks) e rotacionar os expostos | S1–S2 | DevSecOps + Tech leads | Segredos rotacionados e movidos para variáveis seguras / Secrets Manager | D2 |
| 3 | Identidade e acesso | Credential report: MFA obrigatório, desativar chaves sem uso há 90+ dias, inventário de admins | S1–S1 | DevSecOps + SRE | Relatório de acessos; chaves ociosas desativadas | D2 |
| 4 | Evidências e auditoria | Ligar CloudTrail (multi-região, validação, bucket WORM), Config, GuardDuty e Security Hub | S1–S1 | SRE | Trilha de auditoria começa a contar | D1 |
| 5 | API Pix / WAF | WAF na API Pix em modo COUNT (managed rules + rate-based) com logs | S1–S1 | SRE + DevSecOps | Web ACL associada ao ALB; painel de tráfego | D1, D6 |
| 6 | Aplicações Java | Bloquear /actuator/* na borda (regra no WAF/ALB) — mitigação sem deploy | S1–S1 | SRE | Actuator inacessível pela internet | — |
| 7 | Pipeline e supply chain | Template de pipeline com gitleaks + Trivy em modo relatório em todos os repositórios | S1–S2 | DevSecOps | Baseline de vulnerabilidades por serviço | D2 |
| 8 | API Pix / WAF | Reputação de IP, entradas maliciosas e rate limit em BLOCK; alarmes e runbook de incidente | S2–S2 | SRE + DevSecOps | Regras em BLOCK; runbook publicado | 5 |
| 9 | Identidade e acesso | AWS Organizations + contas dev/hml/prod; Identity Center federado ao IdP; permission sets | S2–S3 | DevSecOps + SRE | Modelo de acesso disponível | D3 |
| 10 | Identidade e acesso | Migração piloto de 1 squad para SSO (coexistindo com o acesso antigo) | S3–S3 | DevSecOps + Squad piloto | Guia validado; ajustes de permissão | 9 |
| 11 | Identidade e acesso | Migração das demais squads em ondas, com office hours diários | S4–S6 | DevSecOps + Tech leads | 100% dos acessos humanos via SSO + MFA | 10 |
| 12 | Pipeline e supply chain | Gates bloqueantes para código novo: segredo e CVE CRÍTICA corrigível (dependência e imagem) | S2–S4 | DevSecOps | Checks obrigatórios nos PRs | 7 |
| 13 | Pipeline e supply chain | OIDC Bitbucket → AWS; remover chaves AWS dos pipelines | S3–S5 | DevSecOps + SRE | Zero chave AWS em pipeline | 9 |
| 14 | Containers e Kubernetes | Golden images (distroless/JRE) e templates de Dockerfile e de JVM | S2–S4 | Plataforma | Imagens base aprovadas no ECR | — |
| 15 | Aplicações Java | Onda 1: corrigir CVEs críticas da API Pix e serviços expostos | S2–S5 | Squads + DevSecOps | Onda 1 sem CRÍTICA em produção | 12, D4 |
| 16 | Evidências e auditoria | Matriz controles × evidências validada com Compliance | S3–S4 | DevSecOps + Compliance | Matriz aprovada | D5 |

### Fase 2 (D31–D60) — Endurecimento

_Remover acessos permanentes, endurecer containers e levar as correções Java para produção_

| # | Frente | Tarefa | Semanas | Dono | Entrega | Depende de |
|---|---|---|---|---|---|---|
| 17 | Identidade e acesso | Desativar usuários IAM admin; break-glass com aprovação (JIT, 1h); SCPs | S6–S8 | DevSecOps | Zero admin permanente em produção | 11 |
| 18 | Pipeline e supply chain | SAST e CVE HIGH passam a bloquear; SBOM + assinatura cosign; ECR com tag imutável | S6–S8 | DevSecOps | Supply chain verificável | 12 |
| 19 | Containers e Kubernetes | Kyverno Audit → Enforce por namespace; PSA restricted; NetworkPolicy default-deny | S6–S9 | Plataforma + DevSecOps | Admissão bloqueando pod inseguro | 14 |
| 20 | Containers e Kubernetes | External Secrets + Secrets Manager; EKS Pod Identity | S6–S8 | Plataforma | Zero segredo em Git/variável de texto | 2 |
| 21 | Aplicações Java | Ondas 2 e 3: imagem endurecida + JVM + Actuator protegido, via canary | S6–S11 | Squads + Plataforma | Serviços sem root e sem OOMKilled | 14, 15 |
| 22 | API Pix / WAF | Bot Control em BLOCK nas categorias confirmadas; rate por credencial; anti-enumeração na aplicação | S5–S7 | SRE + Squad Pix | Enumeração contida | 8 |
| 23 | Pessoas e governança | Security champions por squad; treinamento de secure coding e dos gates | S6–S9 | DevSecOps | 1 champion por squad | — |

### Fase 3 (D61–D90) — Evidência e sustentação

_Pacote de evidências, pré-auditoria e ritos que se sustentam sem o especialista_

| # | Frente | Tarefa | Semanas | Dono | Entrega | Depende de |
|---|---|---|---|---|---|---|
| 24 | Evidências e auditoria | Pacote de evidências automatizado (Config, Security Hub, CloudTrail, amostra de releases) | S9–S11 | DevSecOps | Pacote pronto no D80 | 16 |
| 25 | Evidências e auditoria | Pré-auditoria (auditoria interna simulada) e correção de gaps | S11–S12 | Compliance + DevSecOps | Gaps fechados | 24 |
| 26 | API Pix / WAF | Tabletop de incidente da API Pix (bots/enumeração) | S10–S10 | SRE + Segurança | Registro do exercício | 8 |
| 27 | Pessoas e governança | Painel de KPIs para diretoria; rito semanal de vulnerabilidades | S9–S13 | DevSecOps | Rito instalado | — |
| 28 | Pessoas e governança | Congelamento de mudanças estruturais e auditoria | S13–S13 | Diretor | Auditoria | 25 |

## Levando as correções Java para produção sem parar as entregas

- **Ondas por risco:** Onda 1 = API Pix e serviços expostos; Onda 2 = pagamentos internos (folha, contas); Onda 3 = demais.
- **Mudança de plataforma separada de feature:** o time de plataforma (ou o bot de dependências) abre o PR com Dockerfile padrão, flags de JVM, configuração do Actuator e bump do Spring Boot; a squad só revisa e aprova.
- **Gate só para código novo:** dívida herdada vira exceção com dono e prazo; ninguém é bloqueado por um problema que não criou.
- **Deploy progressivo:** canary 10% → 50% → 100% com análise automática de erro e latência e rollback automático (Argo Rollouts).
- **Calendário do Negócio:** sem mudança estrutural em dias de pico de folha de pagamento e de Pix; 20% da capacidade reservada.
- **Patch/minor antes de major:** primeiro fechar CVEs críticas com atualizações compatíveis; upgrades maiores entram no roadmap normal.

## Riscos

| # | Risco | Prob. | Impacto | Mitigação | Dono |
|---|---|---|---|---|---|
| R1 | Migração de acesso trava os desenvolvedores | Média | Alto | Coexistência (chave antiga só é desativada depois que a squad migra), piloto, office hours, guia passo a passo | DevSecOps |
| R2 | WAF bloqueia cliente legítimo (falso positivo) | Média | Alto | COUNT antes de BLOCK, allowlist de parceiros, limites calibrados com dados reais, rollback via Terraform em minutos | SRE |
| R3 | Gates param entregas por causa do backlog herdado | Alta | Médio | Bloqueia só CRÍTICA corrigível em código novo; dívida antiga vira exceção com prazo; capacidade reservada | DevSecOps |
| R4 | Atualização de Spring Boot/dependência quebra serviço | Média | Alto | Ondas por criticidade, testes de regressão, canary com rollback automático, patch/minor antes de major | Squads |
| R5 | Capacidade de plataforma/SRE insuficiente | Alta | Alto | Patrocínio do diretor, 20% das sprints, automação (PRs automáticos de dependência), priorização por risco | Diretor |
| R6 | Auditoria pede histórico anterior à mudança | Média | Alto | CloudTrail/Config ligados no D1; registro da data de início; evidência de processo para o período anterior | DevSecOps |
| R7 | Custo das ferramentas AWS não aprovado | Baixa | Médio | Estimativa na semana 1; managed rules essenciais primeiro; Bot Control só na API Pix | Diretor |
| R8 | IdP corporativo não integra a tempo | Média | Médio | Diretório nativo do Identity Center temporário, com MFA obrigatório | TI corporativa |
| R9 | Falsos positivos de SAST desacreditam o programa | Média | Médio | Modo relatório até calibrar regras; triagem pelos security champions | DevSecOps |
| R10 | Incidente real durante a transição | Média | Alto | GuardDuty e alarmes desde a semana 1; runbook e plantão definidos | SRE |
| R11 | Guardrails padrão do provedor conflitam com requisitos (ex.: SCP de região bloqueando sa-east-1) | Média | Alto | Inventariar SCPs/RCPs herdadas antes de aplicar; testar em conta de laboratório; OU por tipo de conta, sem remover as proteções do provedor | DevSecOps |

## Dependências

| # | Dependência | De quem | Quando |
|---|---|---|---|
| D1 | Aprovação de orçamento AWS de segurança (WAF, Bot Control, Security Hub, GuardDuty) | Diretor | S1 |
| D2 | Acesso administrativo à AWS e ao Bitbucket | Diretor / TI | S1 |
| D3 | IdP corporativo (Entra ID / Google Workspace) para federar o SSO | TI corporativa | S2 |
| D4 | Janelas de mudança com o Negócio (evitar picos de folha e de Pix) | Produto / Operações | S2 |
| D5 | Compliance mapeando requisitos BCB/LGPD na matriz de evidências | Compliance | S3 |
| D6 | Lista de parceiros/PSPs e faixas de IP para allowlist do WAF | Comercial / Operações | S1 |
| D7 | 20% da capacidade das squads reservada para dívida de segurança | Diretor + POs | S1 |

## Indicadores

| Indicador | D30 | D60 | D90 |
|---|---|---|---|
| Acessos humanos à AWS via SSO + MFA | 60% | 100% | 100% |
| Usuários IAM humanos com chave de acesso | -50% | 0 | 0 |
| Repositórios com pipeline e gates | 100% (relatório) | 100% críticos bloqueando | 100% bloqueando |
| CVEs críticas em produção abertas há mais de 7 dias | baseline | -70% | 0 |
| Imagens em produção rodando como root | 0 na Onda 1 | -60% | 0 |
| Reinícios por OOMKilled por semana | baseline | -50% | -80% |
| Tráfego da API Pix inspecionado pelo WAF | 100% | 100% | 100% |
| Controles com evidência automática | 40% | 75% | 100% |

## Trade-offs

| Tema | Opções | Decisão | Ganho | Custo |
|---|---|---|---|---|
| Velocidade × segurança | Bloquear tudo já  ×  bloquear só o crítico | Bloquear CRÍTICA corrigível desde o D1; HIGH e SAST a partir do D60 | Entregas não param | Risco residual de HIGH por 60 dias, monitorado |
| WAF | BLOCK imediato  ×  COUNT por alguns dias | Reputação de IP em BLOCK já; rate limit e Bot Control após 3–7 dias de dados | Nenhum cliente legítimo bloqueado | Alguns dias de exposição parcial |
| Contas AWS | Uma conta  ×  conta por ambiente | Contas dev/hml/prod sob Organizations | Incidente em dev não atinge prod; auditoria clara | Mais gestão (automatizada com Terraform) |
| Ferramentas | Plataforma comercial  ×  open source + nativo AWS | Trivy, gitleaks, Kyverno e serviços AWS agora; reavaliar em 6 meses | Custo baixo, sem lock-in, roda em qualquer CI | Menos painel pronto; integração própria |
| Imagem distroless | Imagem com shell  ×  sem shell | Distroless + kubectl debug (container efêmero) quando precisar | Menos superfície de ataque e menos CVEs | Debug exige procedimento novo |

## Decisões pedidas à diretoria

1. Aprovar o orçamento AWS de segurança (estimativa a validar no Pricing Calculator)
2. Reservar 20% da capacidade das squads por 90 dias para dívida de segurança
3. Patrocinar a regra: a partir do D30 nada vai para produção fora do pipeline
4. Indicar um security champion por squad

## Laboratório AWS (evidência real)

| Controle | Evidência | Como foi verificado |
|---|---|---|
| Guardrails da organização | OU Workloads + SCP paynorte-guardrails; recurso regional permitido em sa-east-1 e negado (SCP) em us-east-1/us-east-2 | Chamadas de leitura via CLI na conta de workload |
| Políticas de base do provedor preservadas | SCP de segurança gerenciada e RCP de perímetro de dados mantidas; SCP de região do provedor movida para a conta de identidade | list-policies-for-target por Root, OU e conta |
| Trilha da organização imutável | CloudTrail multi-região das 3 contas, validação de integridade, bucket com Object Lock e KMS | get-trail-status: IsLogging=true; IsOrganizationTrail=true |
| Conformidade contínua | 11 regras próprias + controles do Security Hub; MFA da raiz passou de NÃO CONFORME para CONFORME após correção | describe-compliance-by-config-rule |
| Postura de segurança | Padrões READY; baseline de conta de custo zero aplicado nas 2 contas | get-enabled-standards |
| Detecção e alerta | Alarme de uso da raiz disparou no login da raiz e notificou por SNS | describe-alarm-history (OK → ALARM) |
| Publicação sem chave | Push via OIDC com sub imutável; tag imutável, KMS e scan; ECR e Trivy: 0 CVE crítica | describe-image-scan-findings + job 6 do pipeline |
| Infraestrutura como código rastreável | Estado versionado e com lock em S3; plan sem diferenças nos módulos org, audit e workload | terraform plan -detailed-exitcode = 0 |
| Mudança só por PR com gates | main protegida (6 checks obrigatórios, sem bypass); PR com Log4Shell BLOCKED; imagem assinada e verificada (cosign) | Ruleset ativo; push direto recusado (GH013) |

## Lições do ambiente real

| Sintoma | Causa | Correção | Ganho |
|---|---|---|---|
| Scan de dependências falhou com HTTP 429 | Maven Central limita requisições por IP dos runners | Cache Maven local + scan offline | Pipeline mais rápido e imune a limite externo |
| Assinatura procurou a imagem no Docker Hub | Digest local diferente do digest do registry | Assinar pelo digest retornado no push | Assina exatamente o que foi publicado |
| Config não gravava no bucket de evidências | Object Lock exige checksum em todo upload | Bucket próprio para o Config; WORM só na trilha | Evidência imutável preservada |
| Pipeline negado ao assumir a role da AWS | GitHub emite o sub OIDC imutável (IDs de dono e repo) | Política de confiança com IDs (diagnóstico no CloudTrail) | Proteção contra repo-jacking |
| Região de São Paulo bloqueada nas contas | SCP de região padrão do provedor na Root (Deny é cumulativo) | OU Workloads + SCP própria; a do provedor só na conta de identidade | Residência de dados no Brasil |
| Security Hub com padrões INCOMPLETE | Padrões ativados antes do gravador do Config | Dependência explícita no Terraform | Instalação reproduzível em qualquer conta |
