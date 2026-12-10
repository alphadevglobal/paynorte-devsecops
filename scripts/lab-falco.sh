#!/usr/bin/env bash
# Entrega o Falco ao ArgoCD do laboratório (k8s/argocd/falco.yaml) via SSM Run Command:
# nenhuma porta aberta, o nó baixa o manifesto do próprio repositório.
#   scripts/lab-falco.sh            # aplica o manifesto da main
#   scripts/lab-falco.sh <sha>      # aplica o de um commit específico (teste antes do merge)
#   scripts/lab-falco.sh teste      # dispara evento sintético e mostra o alerta (exercício do PB-04)
#   scripts/lab-falco.sh ui         # cria a credencial do Falcosidekick UI dentro do cluster
#   scripts/lab-falco.sh senha-ui   # copia a senha do UI para a área de transferência (macOS)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REGION=${AWS_REGION:-sa-east-1}
REPO_RAW=https://raw.githubusercontent.com/alphadevglobal/paynorte-devsecops
ID=$(terraform -chdir="$ROOT/infra/aws/terraform/lab" output -raw instance_id)
K=/usr/local/bin/k3s

if [[ "${1:-}" == "teste" ]]; then
  # A pix-api é distroless (sem shell); um container efêmero de debug no pod gera o evento
  # que um invasor geraria. O alerta precisa aparecer no Falco e no Datadog em até 2 minutos.
  cmds=(
    "P=\$($K kubectl -n pix get pod -l app.kubernetes.io/name=pix-api -o jsonpath='{.items[0].metadata.name}')"
    "$K kubectl -n pix debug \$P --image=busybox:1.37 --profile=restricted --target=pix-api -q -- sh -c 'id; cat /etc/hostname' || true"
    "sleep 10"
    "$K kubectl -n falco logs ds/falco -c falco --since=2m | grep 'PayNorte processo inesperado' | tail -3"
  )
  comment="PayNorte: exercicio PB-04 (evento sintetico Falco)"
elif [[ "${1:-}" == "ui" ]]; then
  # Senha aleatória gerada no próprio nó; nunca aparece na saída, no Git ou no histórico.
  # Idempotente: se o Secret já existe, nada muda.
  cmds=(
    "$K kubectl create namespace falco --dry-run=client -o yaml | $K kubectl apply -f - >/dev/null"
    "$K kubectl -n falco get secret falcosidekick-ui-auth >/dev/null 2>&1 && { echo 'credencial ja existe'; exit 0; }"
    "$K kubectl -n falco create secret generic falcosidekick-ui-auth --from-literal=FALCOSIDEKICK_UI_USER=admin:\$(openssl rand -base64 18 | tr -d '/+=') >/dev/null && echo 'credencial criada (usuario admin)'"
  )
  comment="PayNorte: credencial do Falcosidekick UI"
elif [[ "${1:-}" == "senha-ui" ]]; then
  cmds=("$K kubectl -n falco get secret falcosidekick-ui-auth -o jsonpath='{.data.FALCOSIDEKICK_UI_USER}' | base64 -d | cut -d: -f2-")
  comment="PayNorte: leitura da senha do Falcosidekick UI"
else
  ref=${1:-main}
  cmds=("$K kubectl apply -f $REPO_RAW/$ref/k8s/argocd/falco.yaml")
  comment="PayNorte: entregar Falco ao ArgoCD"
fi

params=$(jq -cn '{commands: $ARGS.positional}' --args "${cmds[@]}")
cmd=$(aws ssm send-command --region "$REGION" --instance-ids "$ID" --document-name AWS-RunShellScript \
  --comment "$comment" --parameters "$params" --query Command.CommandId --output text)
aws ssm wait command-executed --region "$REGION" --command-id "$cmd" --instance-id "$ID" || true
if [[ "${1:-}" == "senha-ui" ]]; then
  aws ssm get-command-invocation --region "$REGION" --command-id "$cmd" --instance-id "$ID" \
    --query StandardOutputContent --output text | tr -d '\n' | pbcopy
  echo "Senha do Falcosidekick UI copiada (usuario admin)"
  exit 0
fi
aws ssm get-command-invocation --region "$REGION" --command-id "$cmd" --instance-id "$ID" \
  --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
