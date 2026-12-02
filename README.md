# PayNorte · DevSecOps — Case Técnico

[![ci-devsecops](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml/badge.svg?branch=main)](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml)

Plano de 90 dias para deixar a PayNorte (instituição de pagamento fictícia) pronta para a
auditoria regulatória **sem parar as entregas**, com demonstração prática do que é
reproduzível fora da AWS.

![Pipeline](docs/arquitetura-pipeline.png)

## O que tem aqui

| Caminho | Conteúdo | Problema do case |
|---|---|---|
| `app/` | API Spring Boot 4.2 / Java 21: consulta de chave Pix protegida por **OAuth2/JWT** (escopo, emissor, audiência), dados mascarados, anti-enumeração por cliente autenticado e Actuator protegido | 4, 5 |
| `app/Dockerfile` | Multi-stage, **distroless**, UID **65532**, JVM com `MaxRAMPercentage`, base fixada por digest | 3, 4 |
| `.github/workflows/ci-devsecops.yml` | Pipeline com gates: gitleaks, testes, Semgrep, **Trivy SCA (falha em CRÍTICA)**, Trivy config, Kyverno CLI, imagem não-root, scan da imagem, SBOM, cosign, ECR via **OIDC** | 2, 3, 6 |
| `k8s/base` | Namespace PSA `restricted`, securityContext restrito, requests/limits, probes, **NetworkPolicy** default-deny, PDB | 3, 4 |
| `k8s/policies/kyverno` | `ValidatingPolicy` (CEL): não-root, rootfs RO, limits, probes, registries confiáveis, sem `:latest` | 3 |
| `k8s/argocd` | AppProject + Application GitOps (selfHeal) | 2 |
| `k8s/aws-reference` | External Secrets (Secrets Manager) e Ingress ALB com WAF | 2, 5 |
| `infra/aws/terraform/org` | Conta de gerenciamento: OU Workloads e SCP `paynorte-guardrails` (residência de dados em sa-east-1, sem root, sem credencial longa) | 1, 6 |
| `infra/aws/terraform/audit` | Conta de gerenciamento: CloudTrail **da organização** (WORM), Config + regras, GuardDuty, Security Hub (FSBP + CIS), alarmes CIS, orçamento | 6 |
| `infra/aws/terraform` | Conta de workload: ECR (tag imutável, scan, KMS), role OIDC do GitHub, **WAF da API Pix**, permission sets | 1, 2, 5 |
| `docs/` | Guia IAM passo a passo, evidências de auditoria, runbook de incidente, roteiro da demo, arquitetura | 1, 5, 6 |
| `presentation/build/` | Gerador dos diagramas de arquitetura (`docs/*.svg` e `*.png`) | — |

## Rodar localmente (macOS)

Pré-requisitos (uma vez):

```bash
brew install openjdk@21 maven colima docker docker-buildx kind kubernetes-cli helm trivy gitleaks kyverno hadolint
```

```bash
make docker-up      # runtime Docker (Colima)
make ci-local       # todos os gates do pipeline, localmente
make up             # cluster kind + Kyverno + imagem + Secret + deploy
make verify         # evidências: não-root, JVM x limite, Actuator, NetworkPolicy, admissão
make demo-vuln      # gate barrando Log4Shell (CVE-2021-44228)
```

API (exige token OAuth2/JWT com escopo `pix.keys.read`): `make port-forward` e, em outro terminal,
`curl -H "Authorization: Bearer $(make -s token)" localhost:8080/api/v1/pix/keys/12345678909`.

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
- **Defesa em camadas na API Pix**: WAF segura volume e bots; a aplicação pune o padrão de
  enumeração (consulta a chave inexistente custa 3× mais fichas).

Premissas, riscos e cronograma: [`docs/plano-90-dias.md`](docs/plano-90-dias.md).
Configuração da conta AWS: [`docs/aws-iam-setup.md`](docs/aws-iam-setup.md).
