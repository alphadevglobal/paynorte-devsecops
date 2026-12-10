#!/usr/bin/env bash
# Simulador de PSPs no laboratório (k8s/simulador): tráfego Pix contínuo para o Datadog.
#   scripts/lab-simulador.sh segredos     # certificados + tokens dos PSPs -> Secrets Manager -> Secret no cluster
#   scripts/lab-simulador.sh              # entrega o simulador ao ArgoCD (manifesto da main)
#   scripts/lab-simulador.sh <sha>        # idem, de um commit específico (teste antes do merge)
#   scripts/lab-simulador.sh status       # última execução: resumo por resultado
#
# Segurança: a chave que assina tokens NÃO vai para o cluster. Cada PSP simulado recebe um token
# já emitido, vinculado ao certificado dele (RFC 8705) e com validade de 7 dias; renovar = rodar
# "segredos" de novo. O material passa pelo Secrets Manager (paynorte/lab/*, que só o nó lê) e
# nunca aparece em parâmetro de comando, saída ou Git.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REGION=${AWS_REGION:-sa-east-1}
REPO_RAW=https://raw.githubusercontent.com/alphadevglobal/paynorte-devsecops
SECRET=paynorte/lab/pix-simulador
TTL=${TTL:-604800}
LEGIT="psp-banco-norte psp-coop-sul psp-fintech-x"
ID=$(terraform -chdir="$ROOT/infra/aws/terraform/lab" output -raw instance_id)
K=/usr/local/bin/k3s

run() { # comentário comando...
  local comment=$1; shift
  local params cmd
  params=$(jq -cn '{commands: $ARGS.positional}' --args "$@")
  cmd=$(aws ssm send-command --region "$REGION" --instance-ids "$ID" --document-name AWS-RunShellScript \
    --comment "$comment" --parameters "$params" --query Command.CommandId --output text)
  aws ssm wait command-executed --region "$REGION" --command-id "$cmd" --instance-id "$ID" || true
  aws ssm get-command-invocation --region "$REGION" --command-id "$cmd" --instance-id "$ID" \
    --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
}

case "${1:-main}" in
  segredos)
    # certificados de cliente (CA PayNorte de laboratório); KUBECONFIG vazio: não mexe em cluster local
    KUBECONFIG=/dev/null "$ROOT/scripts/mtls-dev-certs.sh" $LEGIT psp-suspeito >/dev/null
    M="$ROOT/.secrets/mtls"
    alb=$(terraform -chdir="$ROOT/infra/aws/terraform/lab" output -raw alb_dns_name)
    umask 077
    tmp=$(mktemp -d "$ROOT/.secrets/sim.XXXXXX")
    trap 'find "$tmp" -type f -exec rm -f {} + ; rmdir "$tmp"' EXIT
    args=(--arg alb "$alb" --rawfile ca "$M/ca.crt")
    filter='{"alb-host": $alb, "ca.crt": $ca}'
    for p in $LEGIT psp-suspeito; do
      scope="pix.keys.read pix.payments.write"
      [[ $p == psp-suspeito ]] && scope="pix.keys.read"
      "$ROOT/scripts/issue-token.sh" "$p" "$scope" "$TTL" "$M/$p.crt" > "$tmp/$p.token"
      v=${p//-/_}
      args+=(--rawfile "${v}_crt" "$M/$p.crt" --rawfile "${v}_key" "$M/$p.key" --rawfile "${v}_tok" "$tmp/$p.token")
      filter="$filter + {\"$p.crt\": \$${v}_crt, \"$p.key\": \$${v}_key, \"$p.token\": (\$${v}_tok|rtrimstr(\"\\n\"))}"
    done
    jq -n "${args[@]}" "$filter" > "$tmp/secret.json"
    if aws secretsmanager describe-secret --region "$REGION" --secret-id "$SECRET" >/dev/null 2>&1; then
      aws secretsmanager put-secret-value --region "$REGION" --secret-id "$SECRET" --secret-string "file://$tmp/secret.json" >/dev/null
    else
      aws secretsmanager create-secret --region "$REGION" --name "$SECRET" --secret-string "file://$tmp/secret.json" \
        --description "PayNorte lab - simulador de PSPs (scripts/lab-simulador.sh)" \
        --tags Key=Project,Value=paynorte-devsecops >/dev/null
    fi
    echo "segredo $SECRET ok (tokens válidos por $((TTL / 86400)) dias)"
    # o nó lê o segredo (IAM: paynorte/lab/*) e cria o Secret do Kubernetes, um arquivo por campo
    run "PayNorte: credenciais do simulador" \
      "set -e; d=\$(mktemp -d); chmod 700 \$d" \
      "aws secretsmanager get-secret-value --region $REGION --secret-id $SECRET --query SecretString --output text > \$d/s.json" \
      "for k in \$(jq -r 'keys[]' \$d/s.json); do jq -r --arg k \"\$k\" '.[\$k]' \$d/s.json > \"\$d/f-\$k\"; done" \
      "$K kubectl create namespace pix-simulador --dry-run=client -o yaml | $K kubectl apply -f - >/dev/null" \
      "args=''; for f in \$d/f-*; do args=\"\$args --from-file=\${f##*/f-}=\$f\"; done; $K kubectl -n pix-simulador create secret generic pix-simulador \$args --dry-run=client -o yaml | $K kubectl apply -f -" \
      "shred -u \$d/*; rmdir \$d"
    ;;
  status)
    run "PayNorte: status do simulador" \
      "$K kubectl -n pix-simulador get cronjob,jobs" \
      "P=\$($K kubectl -n pix-simulador get pods --sort-by=.metadata.creationTimestamp -o name | tail -1); [ -n \"\$P\" ] && $K kubectl -n pix-simulador logs \$P --tail=30 || echo 'sem execução ainda'"
    ;;
  *)
    ref=$1
    patch=()
    # teste antes do merge: o ArgoCD acompanha o commit informado; "main" volta ao normal
    [[ $ref != main ]] && patch=("$K kubectl -n argocd patch application pix-simulador --type merge -p '{\"spec\":{\"source\":{\"targetRevision\":\"$ref\"}}}'")
    run "PayNorte: entregar simulador ao ArgoCD" "$K kubectl apply -f $REPO_RAW/$ref/k8s/argocd/simulador.yaml" ${patch[@]+"${patch[@]}"}
    ;;
esac
