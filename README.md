# PayNorte · DevSecOps — Case Técnico

[![ci-devsecops](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml/badge.svg?branch=main)](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml)

Plano de 90 dias para deixar a PayNorte (instituição de pagamento fictícia) pronta para a
auditoria regulatória **sem parar as entregas**, com demonstração prática do que é
reproduzível fora da AWS.

![Pipeline](docs/arquitetura-pipeline.png)

## O que tem aqui

| Caminho | Conteúdo | Problema do case |
|---|---|---|
| `app/` | API Spring Boot 4.2 / Java 21: consulta de chave Pix com **mTLS** e token **OAuth2/JWT vinculado ao certificado** (RFC 8705), dados mascarados, anti-enumeração por cliente autenticado, Actuator e **Swagger** protegidos na porta de gestão | 4, 5 |
| `app/Dockerfile` | Multi-stage, **distroless**, UID **65532**, JVM com `MaxRAMPercentage`, base fixada por digest | 3, 4 |
| `.github/workflows/ci-devsecops.yml` | Pipeline com gates: gitleaks, testes, **SAST** (Semgrep), **Trivy SCA (falha em CRÍTICA)**, Trivy config, Kyverno CLI, imagem não-root, scan da imagem, SBOM, cosign, ECR via **OIDC**, **DAST** autenticado com mTLS (OWASP ZAP) e quality gate do **SonarQube Cloud** | 2, 3, 6 |
| `k8s/base` | Namespace PSA `restricted`, securityContext restrito, requests/limits, probes, **NetworkPolicy** default-deny, PDB | 3, 4 |
| `k8s/policies/kyverno` | `ValidatingPolicy` (CEL): não-root, rootfs RO, limits, probes, registries confiáveis, sem `:latest` | 3 |
| `k8s/argocd` | AppProject + Applications GitOps (selfHeal): cluster local e laboratório AWS | 2 |
| `k8s/overlays/aws` | Overlay do laboratório AWS: imagem por **digest** assinado, ALB com mTLS repassando o certificado | 2, 5 |
| `k8s/aws-reference` | External Secrets (Secrets Manager) e Ingress ALB com WAF | 2, 5 |
| `infra/aws/terraform/org` | Conta de gerenciamento: OU Workloads e SCP `paynorte-guardrails` (residência de dados em sa-east-1, sem root, sem credencial longa) | 1, 6 |
| `infra/aws/terraform/audit` | Conta de gerenciamento: CloudTrail **da organização** (WORM), Config + regras, GuardDuty, Security Hub (FSBP + CIS), alarmes CIS, orçamento | 6 |
| `infra/aws/terraform` | Conta de workload: ECR (tag imutável, scan, KMS), role OIDC do GitHub, permission sets | 1, 2 |
| `infra/aws/terraform/modules/waf` | **WAF da API Pix**: regras gerenciadas + personalizadas (alavanca de User-Agent para incidente, modelo positivo da rota, limites de tamanho, rate limit por IP e por credencial), logs de 2 anos | 5 |
| `infra/aws/terraform/platform` | Rede (3 AZs, NAT, endpoints, flow logs) e **EKS 1.36** de produção (endpoint privado, KMS, IMDSv2, nós sem IP público) — validado com `plan` | 2, 3, 4 |
| `infra/aws/terraform/lab` | **Laboratório aplicado**: EC2 com k3s + **ArgoCD**, sem porta de entrada (acesso só por SSM), ALB **interno** com mTLS + WAF | 2, 4, 5 |
| `infra/aws/terraform/datadog` | **Datadog como código**: forwarder (versão fixa, chave no Secrets Manager), integração AWS por role, monitores, dashboard | 5, 6 |
| `observability/datadog` | Dashboard e **notebook de investigação** (sumário executivo, linha do tempo, IoCs, operações, sistemas afetados, plano de ação) | 5, 6 |
| `docs/` | Guia IAM, evidências de auditoria, **conformidade com o Manual de Segurança do SFN (Pix)**, **resposta a incidentes** (plano, matriz de cenários, playbooks), **backup e RTO/RPO**, acesso ao laboratório, tour pelo console AWS, **teste do WAF com GoTestWAF**, **transações Pix simuladas** ([docs/transacoes-simuladas.md](docs/transacoes-simuladas.md)), roteiro da demo, arquitetura | 1, 5, 6 |
| `presentation/build/` | Gerador dos diagramas de arquitetura (`docs/*.svg` e `*.png`) | — |

## Rodar localmente (macOS)

Pré-requisitos (uma vez):

```bash
brew install openjdk@21 maven colima docker docker-buildx kind kubernetes-cli helm trivy gitleaks kyverno hadolint
```

```bash
make docker-up      # runtime Docker (Colima)
make ci-local       # todos os gates do pipeline, localmente
make up             # cluster kind + Kyverno + imagem + Secrets (Actuator, JWT, certificados mTLS) + deploy
make verify         # evidências: não-root, JVM x limite, Actuator/Swagger, mTLS, NetworkPolicy, admissão
make demo-vuln      # gate barrando Log4Shell (CVE-2021-44228)
```

API (mTLS + token vinculado ao certificado do cliente): `make port-forward` e, em outro terminal,

```bash
curl --cacert .secrets/mtls/ca.crt --cert .secrets/mtls/psp-demo.crt --key .secrets/mtls/psp-demo.key \
  -H "Authorization: Bearer $(make -s token CLIENT=psp-demo)" https://localhost:8443/api/v1/pix/keys/12345678909
```

Swagger (somente leitura, credencial do Actuator): `http://localhost:8081/actuator/swagger-ui`.

## Laboratório na AWS (sa-east-1)

A API Pix **não tem URL pública**: no Pix real a comunicação é por rede privada (RSFN) com
lista de IPs autorizados. O laboratório segue a mesma ideia: nenhuma porta aberta para a
internet, acesso pelo AWS Systems Manager (Session Manager), com trilha no CloudTrail.

| Ferramenta | Como acessar | Como pedir acesso |
|---|---|---|
| Repositório | https://github.com/alphadevglobal/paynorte-devsecops | Público |
| Pipeline | [GitHub Actions](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml) | Público (leitura) |
| SonarQube Cloud | https://sonarcloud.io/project/overview?id=alphadevglobal_paynorte-devsecops | Público (leitura); escrita por convite na organização `alphadevglobal` |
| ArgoCD | `scripts/lab-tunnel.sh argocd` → https://localhost:9443 | Laboratório: acesso ao vivo pelo apresentador (senha inicial só no cluster, nunca em documento). Produção: SSO via Identity Center |
| API Pix (ALB + WAF + mTLS) | `scripts/lab-tunnel.sh api` → https://pix-api.lab.paynorte.internal:8443 | Certificado de cliente emitido pela CA PayNorte + credencial OAuth2 |
| Swagger | `scripts/lab-tunnel.sh swagger` → http://localhost:8081/actuator/swagger-ui | Credencial do Actuator (Secrets Manager), só para o time |
| Datadog | Dashboard "PayNorte · API Pix · Segurança" e notebook de investigação | Convite na organização Datadog, papel somente leitura |

Verificado no laboratório pelo túnel: `curl` com certificado e token leva **403 do WAF**; cliente
sem certificado é recusado no handshake; token roubado usado com outro certificado válido leva
**401**; cliente legítimo com o próprio certificado recebe **200** com dados mascarados. ArgoCD
`Synced/Healthy` com a imagem por digest assinada; Datadog com integração AWS, logs do WAF e da
VPC, agente no cluster, 5 monitores, dashboard e notebook, tudo aplicado por Terraform.

Credenciais nunca aparecem em documento, apresentação ou chat: ficam no Secrets Manager e
são entregues por SSO ou na hora da demo.

```bash
AWS_PROFILE=paynorte-workload scripts/lab-secrets.sh            # certificados e segredos -> Secrets Manager/ACM
terraform -chdir=infra/aws/terraform/lab apply                  # rede, EC2 (k3s + ArgoCD), ALB interno, WAF
AWS_PROFILE=paynorte-workload scripts/lab-tunnel.sh argocd      # UI do ArgoCD (sem porta aberta)
terraform -chdir=infra/aws/terraform/lab destroy                # ~US$ 3/dia: destruir após a demo
```

## Evidências no GitHub

- **Pipeline falhando com vulnerabilidade:** o [PR #1](https://github.com/alphadevglobal/paynorte-devsecops/pull/1)
  adiciona `log4j-core 2.14.1` e é bloqueado no job **4 · SCA** (CVE-2021-44228, CRITICAL); o job da imagem nem roda.
- **Pipeline verde na `main`:** imagem não-root, 0 CVE crítica corrigível, SBOM atestado e assinatura keyless
  publicados em `ghcr.io/alphadevglobal/pix-api` e no **Amazon ECR em sa-east-1** (via OIDC, sem chave de acesso).
- **Ambiente AWS aplicado:** guardrails da organização, trilha da organização imutável, Config, GuardDuty e
  Security Hub ativos; SCP testada na prática (recurso regional permitido em sa-east-1 e negado em outras regiões).
- **Verificar a assinatura** (qualquer pessoa, sem chave):

```bash
cosign verify ghcr.io/alphadevglobal/pix-api:sha-<commit> --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity-regexp '^https://github.com/alphadevglobal/paynorte-devsecops/'
```

## Decisões principais

- **Gate bloqueia só o que é crítico e corrigível** desde o dia 1; HIGH e SAST entram em modo
  relatório e viram bloqueio no dia 60 — segurança sem travar entregas.
- **Nenhuma credencial de longa duração**: pessoas via SSO + MFA, pipeline via OIDC, pods via
  EKS Pod Identity, segredos via Secrets Manager + External Secrets.
- **O que foi escaneado é o que roda**: a imagem é publicada pelo mesmo ID que passou no scan,
  assinada (cosign) e com SBOM atestado; tags imutáveis no ECR.
- **Defesa em camadas na API Pix**: WAF segura volume, ferramentas e bots; o mTLS com token
  vinculado ao certificado torna inútil um token vazado; a aplicação pune o padrão de
  enumeração (consulta a chave inexistente custa 3× mais fichas).
- **Requisitos do BCB rastreados até o código**: [`docs/conformidade-bcb-pix.md`](docs/conformidade-bcb-pix.md)
  mapeia o Manual de Segurança do SFN, vol. II (Pix), para controles e evidências.

Premissas, riscos e cronograma: [`docs/plano-90-dias.md`](docs/plano-90-dias.md).
Configuração da conta AWS: [`docs/aws-iam-setup.md`](docs/aws-iam-setup.md).
