#!/usr/bin/env bash
# Laboratório AWS: publica o material sensível FORA do Terraform (não fica no state):
#  - certificado do ALB no ACM (servidor pix-api.lab.paynorte.internal, CA de laboratório);
#  - Secrets Manager: certificados do pod, chave pública JWT, credencial do Actuator.
# A instância lê só o prefixo paynorte/lab/* (IAM) e cria os Secrets do Kubernetes.
# Uso: AWS_PROFILE=paynorte-workload scripts/lab-secrets.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
S="$ROOT/.secrets"; M="$S/mtls"
REGION=${AWS_REGION:-sa-east-1}
PREFIX=${PREFIX:-paynorte/lab}
"$ROOT/scripts/jwt-dev-keys.sh" >/dev/null
"$ROOT/scripts/mtls-dev-certs.sh" >/dev/null
umask 077
tmp=$(mktemp -d "$S/lab.XXXXXX")
trap 'find "$tmp" -type f -exec rm -f {} + ; rmdir "$tmp"' EXIT

put() { # nome arquivo-json
  if aws secretsmanager describe-secret --region "$REGION" --secret-id "$PREFIX/$1" >/dev/null 2>&1; then
    aws secretsmanager put-secret-value --region "$REGION" --secret-id "$PREFIX/$1" --secret-string "file://$2" >/dev/null
  else
    aws secretsmanager create-secret --region "$REGION" --name "$PREFIX/$1" --secret-string "file://$2" \
      --description "PayNorte lab - criado por scripts/lab-secrets.sh" --tags Key=Project,Value=paynorte-devsecops >/dev/null
  fi
  echo "segredo $PREFIX/$1 ok"
}

jq -n --rawfile c "$M/pix-api.crt" --rawfile k "$M/pix-api.key" --rawfile a "$M/ca.crt" \
  '{"tls.crt":$c,"tls.key":$k,"ca.crt":$a}' > "$tmp/tls.json"
jq -n --rawfile p "$S/jwt-public.pem" '{"public.pem":$p}' > "$tmp/jwt.json"
if [[ ! -f "$S/lab-actuator-password" ]]; then openssl rand -base64 24 | tr -d '/+=' | cut -c1-24 > "$S/lab-actuator-password"; fi
jq -n --rawfile p "$S/lab-actuator-password" '{"username":"actuator","password":($p|rtrimstr("\n"))}' > "$tmp/act.json"
put pix-api-tls "$tmp/tls.json"
put pix-api-jwt "$tmp/jwt.json"
put pix-api-actuator "$tmp/act.json"

# Certificado do ALB no ACM (reimporta no mesmo ARN se já existir)
arn_file="$S/lab-acm-arn"
args=(--region "$REGION" --certificate "fileb://$M/pix-api.crt" --private-key "fileb://$M/pix-api.key" --certificate-chain "fileb://$M/ca.crt")
if [[ -s "$arn_file" ]]; then
  aws acm import-certificate "${args[@]}" --certificate-arn "$(cat "$arn_file")" >/dev/null
else
  aws acm import-certificate "${args[@]}" --tags Key=Project,Value=paynorte-devsecops --query CertificateArn --output text > "$arn_file"
fi
echo "certificado do ALB no ACM ok"
printf 'alb_certificate_arn = "%s"\n' "$(cat "$arn_file")" > "$ROOT/infra/aws/terraform/lab/terraform.tfvars"
echo "infra/aws/terraform/lab/terraform.tfvars atualizado (ignorado pelo Git)"
