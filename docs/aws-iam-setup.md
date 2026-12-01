# Configurando a conta AWS do jeito certo (passo a passo)

> **Princípio:** não vamos criar usuário IAM com chave de acesso. Esse é exatamente o
> problema nº 1 do case. Usaremos **IAM Identity Center (SSO)** para pessoas e **OIDC**
> para o GitHub Actions. Toda credencial é temporária.

Tempo total: ~45 min. Os passos que envolvem senha, MFA e aceite de termos são feitos
no console; o resto é Terraform, executado com o perfil SSO já configurado.

---

## Parte A — Blindar a conta root (10 min)

A conta root (e-mail usado no cadastro) tem poder ilimitado. Ela será usada só agora e
depois guardada.

1. Entre em <https://console.aws.amazon.com> como **Root user** com o e-mail da conta.
2. Canto superior direito → nome da conta → **Security credentials**.
3. Em **Multi-factor authentication (MFA)** → **Assign MFA device**.
   - Prefira **Passkey ou chave de segurança**; alternativa: **Authenticator app**.
   - Registre **dois** dispositivos (um reserva guardado em local seguro).
4. Na mesma página, em **Access keys**, confirme que **não existe nenhuma**. Se existir, apague.
5. Nome da conta → **Account** → **Alternate contacts**: preencha *Security*, *Billing* e
   *Operations* (para a AWS avisar sobre incidentes).
6. Na mesma página **Account** → **IAM user and role access to Billing information** →
   **Edit** → **Activate** (assim o seu usuário SSO consegue ver custos sem usar root).

## Parte B — AWS Organizations (5 min)

Organizations é gratuito e é pré-requisito para SSO em contas AWS e para SCPs (guardrails).

7. Console → **AWS Organizations** → **Create an organization** (all features).
   Esta conta passa a ser a *management account*.
8. *(Opcional, para demonstrar segregação de ambientes)*: **Add an AWS account** →
   **Create an AWS account** para `paynorte-dev` e `paynorte-prod`.
   Cada conta precisa de um e-mail único — se o seu provedor aceitar, use
   `contato+paynorte-dev@seudominio` e `contato+paynorte-prod@seudominio`.
   Crie a OU **Workloads** e mova as duas contas para ela.

## Parte C — IAM Identity Center / SSO (15 min)

9. Console → **IAM Identity Center** → confira que a região no topo é **São Paulo (sa-east-1)**
   → **Enable** (instância de organização).
10. **Settings** → **Authentication** → **Multi-factor authentication** → **Configure**:
    - *Prompt users for MFA*: **Every time they sign in**
    - *Users can authenticate with*: **Security keys and built-in authenticators** + **Authenticator apps**
    - *If a user does not yet have a registered MFA device*: **Require them to register an MFA device at sign in**
11. **Groups** → **Create group** → `platform-admins`.
12. **Users** → **Add user** → seu nome de usuário e um e-mail **pessoal seu** (não o da root)
    → adicione ao grupo `platform-admins`.
13. **Permission sets** → **Create permission set**:
    - **Predefined** → `AdministratorAccess` → nome `BootstrapAdmin` → **Session duration: 1 hour**.
    - Crie outro: **Predefined** → `ReadOnlyAccess` → nome `ReadOnly` → 8 hours.
14. **AWS accounts** → marque a conta de gerenciamento → **Assign users or groups** →
    grupo `platform-admins` → permission sets `BootstrapAdmin` e `ReadOnly` → **Submit**.
15. **Dashboard** → copie o **AWS access portal URL** (`https://d-xxxxxxxxxx.awsapps.com/start`).
16. Abra o e-mail de convite, defina a senha e registre o MFA.
17. **Saia da conta root.** A partir daqui, entre sempre pelo portal SSO.

> Por que `BootstrapAdmin` com 1 hora? É o "break-glass" desta conta de estudo. No modelo da
> PayNorte (ver `infra/aws/terraform/identity-center.tf`) ninguém tem admin permanente em produção.

## Parte D — AWS CLI local sem chave de acesso (5 min)

```bash
aws configure sso
```

Responda:

| Pergunta | Resposta |
|---|---|
| SSO session name | `paynorte` |
| SSO start URL | a URL do passo 15 |
| SSO region | `sa-east-1` |
| SSO registration scopes | *(Enter)* |

O navegador abre para você aprovar. Depois escolha a conta, a role `BootstrapAdmin`,
região padrão `sa-east-1`, saída `json` e nome de perfil **`paynorte-admin`**.

Teste:

```bash
aws sso login --profile paynorte-admin
```

```bash
aws sts get-caller-identity --profile paynorte-admin
```

O `~/.aws/config` não guarda segredo nenhum; o token fica em cache e expira sozinho.

## Parte E — Baseline de segurança e OIDC do GitHub via Terraform (10 min)

Com o perfil SSO ativo, aplique o baseline:

```bash
cd infra/aws/terraform && cp terraform.tfvars.example terraform.tfvars
```

Edite `terraform.tfvars` (usuário do GitHub e e-mail de alertas) e rode:

```bash
AWS_PROFILE=paynorte-admin terraform init && AWS_PROFILE=paynorte-admin terraform plan -out tfplan
```

```bash
AWS_PROFILE=paynorte-admin terraform apply tfplan
```

Isso cria: role OIDC para o GitHub Actions (só a branch `main` deste repositório, só push
no ECR da pix-api), ECR com tag imutável e scan, CloudTrail com validação de integridade e
bucket WORM, Config com regras, GuardDuty, Security Hub (FSBP + CIS), Access Analyzer,
alarmes CIS e orçamento mensal.

Depois, registre a role no GitHub (variável, não segredo — ARN não é sensível):

```bash
gh variable set AWS_ROLE_ARN --body "$(terraform output -raw github_actions_role_arn)"
```

Confirme a assinatura do e-mail de alertas que o SNS vai enviar.

## Custos esperados nesta conta de estudo

| Item | Custo |
|---|---|
| Organizations, Identity Center, IAM, OIDC, Access Analyzer (externo) | grátis |
| CloudTrail (1ª trilha de eventos de gerenciamento) | grátis + centavos de S3 |
| GuardDuty / Security Hub | 30 dias de trial; depois poucos US$/mês numa conta vazia |
| AWS Config | ~US$ 0,003 por item registrado |
| ECR | centavos (armazenamento) |
| **WAF** (desligado por padrão) | ~US$ 5/Web ACL + US$ 1/regra + Bot Control ~US$ 10/mês |
| **EKS** (não criado) | ~US$ 73/mês só o control plane — por isso a Parte 1 roda no kind |

O orçamento (`monthly_budget_usd`, padrão US$ 30) avisa por e-mail em 80% e 100%.

## O que nunca fazer

- Criar usuário IAM com access key "só para testar" (o alarme `access-key-create` dispara).
- Usar a root no dia a dia.
- Colocar `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` em segredo do GitHub — use a role OIDC.
