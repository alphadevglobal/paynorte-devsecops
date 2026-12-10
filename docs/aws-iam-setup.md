# Configurando a conta AWS do jeito certo (passo a passo)

> **Princípio:** não vamos criar usuário IAM com chave de acesso. Esse é exatamente o
> problema nº 1 do case. Usaremos **IAM Identity Center (SSO)** para pessoas e **OIDC**
> para o GitHub Actions. Toda credencial é temporária.

Tempo total: ~45 min. Os passos que envolvem senha, MFA e aceite de termos são feitos
no console; o resto é Terraform, executado com o perfil SSO já configurado.

> **Idioma do console.** O console da AWS pode estar em português ou em inglês (segue o
> idioma do navegador). Por isso cada botão aparece aqui nos dois: **Português** (*English*).
> A tradução da AWS pode variar um pouco; na dúvida, use o **link direto** de cada passo.
> Para trocar o idioma: <https://console.aws.amazon.com/settings/home> → **Idioma** (*Language*).

> **Conta criada pela nova experiência da AWS (2026)?** Se ao entrar você vê o
> **AWS Settings** (`settings.aws.com`) com "Projetos", o login é por **AWS Builder ID** e a
> AWS já criou uma organização com uma conta de gerenciamento, uma conta de workload e uma
> conta **Identity Delegated Admin**. Depois de **ativar os recursos avançados**:
> - a Parte B já está feita (organização existe; crie contas novas pelo Organizations);
> - o Identity Center já está habilitado e é administrado pela conta Identity Delegated Admin;
> - a AWS anexa SCPs/RCPs próprias na Root, incluindo uma restrição de região que **bloqueia
>   sa-east-1**. O módulo [`infra/aws/terraform/org`](../infra/aws/terraform/org/README.md)
>   reorganiza isso (OU Workloads + residência de dados em São Paulo) sem remover as proteções da AWS;
> - o limite de gastos é removido: crie um orçamento imediatamente.

---

## Parte A — Blindar a conta root (10 min)

A conta root (e-mail usado no cadastro) tem poder ilimitado. Ela será usada só agora e
depois guardada.

1. Entre em <https://console.aws.amazon.com> escolhendo **Usuário raiz** (*Root user*) e o
   e-mail da conta. Se a tela pedir "ID da conta ou alias" e nome de usuário, você está no login
   de **usuário do IAM** (*IAM user*): volte e escolha "Usuário raiz".
2. Abra as credenciais da raiz pelo **link direto**:
   <https://console.aws.amazon.com/iam/home#/security_credentials>
   - Pelo menu: canto superior direito → nome da conta → **Credenciais de segurança** (*Security credentials*).
   - Ou: busque **IAM** na barra do topo → painel do IAM → quadro **Recomendações de segurança**
     (*Security recommendations*) → **Adicionar MFA para o usuário raiz** (*Add MFA for root user*).
   - Se aparecer erro de permissão, você não está como raiz (veja o passo 1). Conta recém-criada
     pode levar alguns minutos (às vezes até 24 h) para ser ativada; a AWS avisa por e-mail.
3. Em **Autenticação multifator (MFA)** (*Multi-factor authentication*) → **Atribuir dispositivo
   MFA** (*Assign MFA device*).
   - Prefira **Chave de acesso ou chave de segurança** (*Passkey or security key*); alternativa:
     **Aplicativo autenticador** (*Authenticator app*).
   - Registre **dois** dispositivos (um reserva guardado em local seguro).
4. Na mesma página, em **Chaves de acesso** (*Access keys*), confirme que **não existe nenhuma**.
   Se existir, exclua.
5. Abra a página da conta: <https://console.aws.amazon.com/billing/home#/account>
   (menu: nome da conta → **Conta** / *Account*). Em **Contatos alternativos** (*Alternate contacts*)
   preencha *Segurança*, *Faturamento* e *Operações* (para a AWS avisar sobre incidentes).
6. Na mesma página, em **Acesso de usuários e perfis do IAM às informações de faturamento**
   (*IAM user and role access to Billing information*) → **Editar** (*Edit*) → **Ativar** (*Activate*).
   Assim o seu usuário SSO consegue ver custos sem usar a raiz.

## Parte B — AWS Organizations (5 min)

Organizations é gratuito e é pré-requisito para SSO em contas AWS e para SCPs (guardrails).

7. Abra <https://console.aws.amazon.com/organizations/v2/home> → **Criar uma organização**
   (*Create an organization*), com todos os recursos. Esta conta passa a ser a conta de
   gerenciamento (*management account*).
8. *(Opcional, para demonstrar segregação de ambientes)*: **Adicionar uma conta da AWS**
   (*Add an AWS account*) → **Criar uma conta da AWS** (*Create an AWS account*) para
   `paynorte-dev` e `paynorte-prod`. Cada conta precisa de um e-mail único — se o seu provedor
   aceitar, use `contato+paynorte-dev@seudominio` e `contato+paynorte-prod@seudominio`.
   Crie a unidade organizacional (*OU*) **Workloads** e mova as duas contas para ela.

## Parte C — IAM Identity Center / SSO (15 min)

9. Abra <https://sa-east-1.console.aws.amazon.com/singlesignon/home?region=sa-east-1>
   (confira **América do Sul (São Paulo)** no seletor de região do topo) → **Habilitar** (*Enable*),
   como instância de organização.
10. **Configurações** (*Settings*) → aba **Autenticação** (*Authentication*) → **Autenticação
    multifator** (*Multi-factor authentication*) → **Configurar** (*Configure*):
    - Solicitar MFA: **Sempre que fizerem login** (*Every time they sign in*)
    - Métodos: **Chaves de segurança e autenticadores integrados** (*Security keys and built-in
      authenticators*) + **Aplicativos autenticadores** (*Authenticator apps*)
    - Usuário sem MFA registrado: **Exigir que registrem um dispositivo MFA no login**
      (*Require them to register an MFA device at sign in*)
11. **Grupos** (*Groups*) → **Criar grupo** (*Create group*) → `platform-admins`.
12. **Usuários** (*Users*) → **Adicionar usuário** (*Add user*) → seu nome de usuário e um e-mail
    **pessoal seu** (não o da raiz) → adicione ao grupo `platform-admins`.
13. **Conjuntos de permissões** (*Permission sets*) → **Criar conjunto de permissões**
    (*Create permission set*):
    - **Conjunto de permissões predefinido** (*Predefined*) → `AdministratorAccess` → nome
      `BootstrapAdmin` → **Duração da sessão** (*Session duration*): **1 hora**.
    - Crie outro: predefinido → `ReadOnlyAccess` → nome `ReadOnly` → 8 horas.
14. **Contas da AWS** (*AWS accounts*) → marque a conta de gerenciamento → **Atribuir usuários ou
    grupos** (*Assign users or groups*) → grupo `platform-admins` → conjuntos `BootstrapAdmin` e
    `ReadOnly` → **Enviar** (*Submit*).
15. **Painel** (*Dashboard*) → copie a **URL do portal de acesso da AWS** (*AWS access portal URL*),
    no formato `https://d-xxxxxxxxxx.awsapps.com/start`.
16. Abra o e-mail de convite, defina a senha e registre o MFA.
17. **Saia da conta raiz.** A partir daqui, entre sempre pelo portal SSO.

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
| SSO region | a **Região principal** do Identity Center (Painel → resumo das configurações; nas contas novas costuma ser `us-east-1`) |
| SSO registration scopes | *(Enter)* |

> A região do SSO é onde o Identity Center foi criado (só o login passa por ela). A região
> **padrão do perfil** (`Default client Region`) é outra coisa: use `sa-east-1`.

**Atalho para contas criadas pela nova experiência da AWS:** se o `aws configure sso` disser
*"No AWS accounts are available to you"* (seu usuário ainda não tem permission set), use o
login do console, que também gera credencial temporária:

```bash
aws login --profile paynorte-mgmt
```

Escolha a sessão da **conta de gerenciamento** na tela do navegador.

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

Com o perfil ativo, crie primeiro o bucket de **estado do Terraform** (versionado, criptografado,
com lock nativo), um por conta:

```bash
./scripts/bootstrap-tfstate.sh paynorte-mgmt sa-east-1
```

Depois aplique o baseline (cada módulo tem um `backend.hcl.example` para copiar como `backend.hcl`):

```bash
cd infra/aws/terraform && cp terraform.tfvars.example terraform.tfvars
```

Edite `terraform.tfvars` (usuário do GitHub e e-mail de alertas) e rode:

```bash
AWS_PROFILE=paynorte-admin terraform init -backend-config=backend.hcl && AWS_PROFILE=paynorte-admin terraform plan -out tfplan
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
