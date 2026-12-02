# Plataforma de produção (rede + EKS)

Desenho de produção da API Pix na conta de workload, em `sa-east-1`:

| Camada | O que garante |
|---|---|
| VPC em 3 AZs | Nós e pods só em subnets privadas; subnets públicas só para o ALB (com WAF) |
| NAT por AZ (prod) | Saída controlada e sem ponto único de falha; dev usa um NAT só |
| Flow Logs | Investigação de incidente de rede, criptografados com KMS, 1 ano de retenção |
| Endpoints privados | ECR, STS, Logs, Secrets Manager e EKS Auth sem passar pela internet |
| SG padrão sem regras | Nada usa o security group default |
| EKS | API só privada, Secrets criptografados com KMS, todos os logs do control plane, autenticação por access entries (sem `aws-auth`, sem admin implícito ao criador) |
| Nós | Sem SSH (acesso de emergência via SSM), IMDSv2 obrigatório com hop limit 1, disco criptografado |
| Pods | NetworkPolicy nativa (as mesmas do kind) e EKS Pod Identity: a pix-api lê só os próprios segredos |

## Por que só `terraform plan` neste laboratório

Aplicar tem custo fixo relevante, mesmo sem tráfego: control plane do EKS, NAT Gateways,
endpoints de interface por AZ e nós. Na conta de estudo, a aplicação roda numa VM com k3s e
ArgoCD; este módulo prova o desenho de produção e passa pelos mesmos gates (validate, Trivy, Sonar).

```bash
AWS_PROFILE=paynorte-workload terraform init -backend-config=backend.hcl
```

```bash
AWS_PROFILE=paynorte-workload terraform plan
```
