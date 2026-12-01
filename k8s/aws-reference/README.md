# Referência AWS (não aplicado no kind)

Como os mesmos manifests da `k8s/base` ganham, no EKS de produção:

| Arquivo | O que resolve |
|---|---|
| `external-secret.yaml` | Segredo do Actuator vem do **AWS Secrets Manager** via External Secrets Operator. Nada de segredo no Git ou em variável de pipeline. |
| `ingress-alb-waf.yaml` | API Pix publicada por ALB com **AWS WAF** associado (Web ACL do Terraform em `infra/aws/terraform/waf.tf`), TLS 1.2+ e logs de acesso. |

A ServiceAccount `pix-api` recebe permissão AWS via **EKS Pod Identity** (associação feita no Terraform),
então o pod lê só o próprio segredo — sem chave de acesso.
