#!/usr/bin/env bash
# Acesso ao laboratório AWS SEM portas abertas: túnel do Session Manager pela instância.
#   scripts/lab-tunnel.sh api      -> https://pix-api.lab.paynorte.internal:8443  (ALB + WAF + mTLS)
#   scripts/lab-tunnel.sh argocd   -> https://localhost:9443                      (UI do ArgoCD)
#   scripts/lab-tunnel.sh swagger  -> http://localhost:8081/actuator/swagger-ui   (credencial do Actuator)
#   scripts/lab-tunnel.sh falco    -> http://localhost:2802                      (Falcosidekick UI)
# Requer: AWS CLI + session-manager-plugin, perfil com acesso à conta de workload.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TF="$ROOT/infra/aws/terraform/lab"
REGION=${AWS_REGION:-sa-east-1}
out() { terraform -chdir="$TF" output -raw "$1"; }
ID=$(out instance_id)
case "${1:-}" in
  api)     host=$(out alb_dns_name); local=8443; remote=443
           echo "Use: curl --resolve pix-api.lab.paynorte.internal:8443:127.0.0.1 https://pix-api.lab.paynorte.internal:8443/..." ;;
  argocd)  host=$(out instance_private_ip); local=9443; remote=30090 ;;
  swagger) host=$(out instance_private_ip); local=8081; remote=30081 ;;
  falco)   host=$(out instance_private_ip); local=2802; remote=30282 ;;
  *) echo "uso: $0 api|argocd|swagger|falco" >&2; exit 1 ;;
esac
exec aws ssm start-session --region "$REGION" --target "$ID" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "{\"host\":[\"$host\"],\"portNumber\":[\"$remote\"],\"localPortNumber\":[\"$local\"]}"
