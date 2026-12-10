# Acesso ao laboratório AWS (ArgoCD, API Pix, Swagger)

O laboratório **não tem nenhuma porta aberta para a internet**. Todo acesso passa por um túnel do
AWS Systems Manager (Session Manager): a AWS autentica quem abre o túnel, registra a sessão no
CloudTrail e encaminha uma porta local do seu computador até a instância dentro da VPC.

```
seu computador ──HTTPS (AWS, autenticado)──▶ Session Manager ──▶ instância k3s ──▶ ALB interno / ArgoCD
 localhost:8443 / 9443 / 8081                  (sem porta aberta)
```

## 1. Credencial (nunca senha em documento)

| Quem | Como obtém acesso |
|---|---|
| Time PayNorte | Login no IAM Identity Center (SSO com MFA), permission set com a política `paynorte-lab-tunnel` |
| Avaliador externo | O DevSecOps cria um usuário temporário no Identity Center com o mesmo permission set e expira o acesso após a avaliação |

A política `paynorte-lab-tunnel` (`infra/aws/terraform/lab/access.tf`) só permite **abrir túnel de
port forwarding até a instância do laboratório**: sem shell na máquina, sem leitura de segredos,
sem acesso a nenhum outro recurso.

Configure o perfil uma vez (pede o endereço do portal SSO, que o DevSecOps envia por canal interno):

```bash
aws configure sso --profile paynorte-lab
aws sso login --profile paynorte-lab
```

## 2. Instalação

| Sistema | AWS CLI v2 | Session Manager plugin |
|---|---|---|
| **Windows 10/11** | Instalador MSI: `msiexec.exe /i https://awscli.amazonaws.com/AWSCLIV2.msi` | Instalador `SessionManagerPluginSetup.exe` da documentação da AWS ("Install the Session Manager plugin on Windows") |
| **macOS** | `brew install awscli` | `brew install --cask session-manager-plugin` |
| **Linux (Debian/Ubuntu)** | Pacote oficial `awscli-exe-linux-x86_64.zip` (ver documentação da AWS) | Pacote `session-manager-plugin.deb` (`sudo dpkg -i session-manager-plugin.deb`) |
| **Linux (RHEL/Amazon Linux)** | idem | Pacote `session-manager-plugin.rpm` (`sudo yum install -y session-manager-plugin.rpm`) |

Confirme: `aws --version` e `session-manager-plugin` (deve responder "The Session Manager plugin was
installed successfully").

## 3. Abrir os túneis

O ID da instância e o endereço do ALB são saídas do Terraform (`terraform -chdir=infra/aws/terraform/lab output`)
e são enviados junto com o acesso. Um túnel por terminal; ele fica aberto enquanto o terminal estiver aberto.

**macOS e Linux** (com o repositório clonado):

```bash
export AWS_PROFILE=paynorte-lab
scripts/lab-tunnel.sh argocd    # https://localhost:9443
scripts/lab-tunnel.sh api       # https://pix-api.lab.paynorte.internal:8443
scripts/lab-tunnel.sh swagger   # http://localhost:8081/actuator/swagger-ui
scripts/lab-tunnel.sh falco     # http://localhost:2802 (Falcosidekick UI)
```

**Windows (PowerShell)**, sem precisar do repositório:

```powershell
$env:AWS_PROFILE = "paynorte-lab"
$ID  = "<id-da-instancia>"      # ex.: i-0abc...
$ALB = "<dns-do-alb-interno>"   # ex.: internal-paynorte-lab-pix-....elb.amazonaws.com
$IP  = "<ip-privado-da-instancia>"

# ArgoCD
aws ssm start-session --region sa-east-1 --target $ID --document-name AWS-StartPortForwardingSessionToRemoteHost `
  --parameters "host=$IP,portNumber=30090,localPortNumber=9443"
# API Pix (outro terminal)
aws ssm start-session --region sa-east-1 --target $ID --document-name AWS-StartPortForwardingSessionToRemoteHost `
  --parameters "host=$ALB,portNumber=443,localPortNumber=8443"
# Falcosidekick UI (outro terminal)
aws ssm start-session --region sa-east-1 --target $ID --document-name AWS-StartPortForwardingSessionToRemoteHost `
  --parameters "host=$IP,portNumber=30282,localPortNumber=2802"
# Swagger (outro terminal)
aws ssm start-session --region sa-east-1 --target $ID --document-name AWS-StartPortForwardingSessionToRemoteHost `
  --parameters "host=$IP,portNumber=30081,localPortNumber=8081"
```

## 4. Usar

| Ferramenta | Endereço local | Credencial |
|---|---|---|
| ArgoCD | https://localhost:9443 (certificado autoassinado do laboratório) | Usuário `admin`; senha inicial gerada pelo ArgoCD dentro do cluster, entregue pelo DevSecOps na hora. Em produção: SSO do Identity Center |
| API Pix | https://pix-api.lab.paynorte.internal:8443 | Certificado de cliente emitido pela CA PayNorte + token OAuth2 vinculado ao certificado |
| Swagger | http://localhost:8081/actuator/swagger-ui | Credencial do Actuator (Secrets Manager `paynorte/lab/pix-api-actuator`) |
| Falcosidekick UI | http://localhost:2802 | Usuário `admin`; senha gerada no cluster: `scripts/lab-falco.sh senha-ui` copia para a área de transferência |

O nome `pix-api.lab.paynorte.internal` precisa apontar para `127.0.0.1`, porque o certificado do
servidor foi emitido para ele:

- macOS/Linux: use `curl --resolve pix-api.lab.paynorte.internal:8443:127.0.0.1 ...` ou adicione a
  linha `127.0.0.1 pix-api.lab.paynorte.internal` em `/etc/hosts`.
- Windows: adicione a mesma linha em `C:\Windows\System32\drivers\etc\hosts` (bloco de notas como
  administrador) ou use `curl.exe --resolve`.

Exemplo de consulta (macOS/Linux):

```bash
M=.secrets/mtls
curl --resolve pix-api.lab.paynorte.internal:8443:127.0.0.1 --cacert $M/ca.crt \
  -A "PayNorte-PSP-SDK/1.0" --cert $M/psp-demo.crt --key $M/psp-demo.key \
  -H "Authorization: Bearer $(make -s token)" \
  https://pix-api.lab.paynorte.internal:8443/api/v1/pix/keys/12345678909
```

Com `curl` sem `-A`, a resposta é **403 do WAF**: o laboratório está com a alavanca de incidente
contra clientes HTTP genéricos ligada. Isso é esperado e faz parte da demonstração.

## Tráfego simulado

Um CronJob simula três PSPs consultando e pagando pelo ALB interno, e um PSP suspeito
varrendo chaves. É o que alimenta o painel "Transações em tempo real" do Datadog. Detalhes em
[`transacoes-simuladas.md`](transacoes-simuladas.md); resumo da última execução com
`scripts/lab-simulador.sh status`.

## Rota pública de demonstração (sem túnel)

Para testar o WAF da internet existe uma rota pública opcional (`public_demo_enabled = true` em
`infra/aws/terraform/lab`): `terraform -chdir=infra/aws/terraform/lab output -raw public_url`. Ela
passa por uma Web ACL com as mesmas regras e a API continua exigindo token; o teste com GoTestWAF
está em [`teste-waf-gotestwaf.md`](teste-waf-gotestwaf.md). No Pix real a API não fica na internet.

## 5. Encerrar

`Ctrl+C` no terminal do túnel. A sessão fica registrada no CloudTrail (`StartSession` /
`TerminateSession`) com o usuário do Identity Center, o que serve de evidência de acesso.

## Problemas comuns

| Sintoma | Causa provável |
|---|---|
| `SessionManagerPlugin is not found` | Plugin não instalado ou fora do PATH (reabra o terminal) |
| `AccessDeniedException` em `StartSession` | Permission set sem a política `paynorte-lab-tunnel` ou sessão SSO expirada (`aws sso login`) |
| `TargetNotConnected` | Instância parada ou laboratório destruído |
| Túnel fecha sozinho | Sessão ociosa por 20 minutos; abra de novo |
| `curl: (35)` / `(16)` na API | Faltou o certificado de cliente (`--cert`/`--key`): o ALB recusa no handshake |
