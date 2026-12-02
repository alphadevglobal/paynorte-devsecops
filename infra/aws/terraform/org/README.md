# Guardrails da organização

Roda na **conta de gerenciamento** com credencial temporária (sem chave de acesso):

```bash
aws login --profile paynorte-mgmt
```

```bash
cp terraform.tfvars.example terraform.tfvars   # preencher IDs (arquivo não versionado)
cp backend.hcl.example backend.hcl             # bucket de estado (criado por scripts/bootstrap-tfstate.sh)
```

```bash
AWS_PROFILE=paynorte-mgmt terraform init -backend-config=backend.hcl && AWS_PROFILE=paynorte-mgmt terraform plan -out tfplan
```

```bash
AWS_PROFILE=paynorte-mgmt terraform apply tfplan
```

## Por que a SCP de região da AWS sai da Root

O novo modelo de contas da AWS anexa na Root uma SCP que só permite recursos em us-east-2.
Como SCPs são cumulativas (um Deny herdado não pode ser liberado numa OU abaixo), a
residência de dados em `sa-east-1` só é possível se essa SCP sair da Root. Ela continua
valendo, com o mesmo efeito, direto na conta Identity Delegated Admin.

Ordem segura (nenhuma conta fica sem restrição de região em momento algum):

1. `terraform apply` — cria a OU, move a conta de workload, aplica `paynorte-guardrails`
   na OU e anexa a SCP da AWS direto na conta de identidade.
2. Só então remover a SCP da AWS da Root:

```bash
aws organizations detach-policy --profile paynorte-mgmt --policy-id <ID_DA_SCP_DE_REGIAO_DA_AWS> --target-id <ID_DA_ROOT>
```

As políticas `ManagedAccountSecurityControlPolicy` (SCP) e `ManagedAccountResourceControlPolicy`
(RCP, perímetro de dados) **permanecem na Root**.
