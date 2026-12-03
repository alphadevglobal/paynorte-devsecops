#!/usr/bin/env bash
# Publica (ou atualiza) o notebook de investigação no Datadog a partir do JSON versionado.
# O provider Terraform do Datadog não tem recurso de notebook; a API é chamada direto.
# As chaves vêm do Secrets Manager e vão para um arquivo de cabeçalhos temporário (não
# aparecem na linha de comando nem no histórico do shell).
# Uso: AWS_PROFILE=paynorte-workload DD_SITE=datadoghq.com scripts/datadog-notebook.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REGION=${AWS_REGION:-sa-east-1}
SITE=${DD_SITE:-datadoghq.com}
NB="$ROOT/observability/datadog/notebook-investigacao-enumeracao.json"
ID_FILE="$ROOT/.secrets/datadog-notebook-id"
umask 077
mkdir -p "$ROOT/.secrets"
hdr=$(mktemp "$ROOT/.secrets/dd-hdr.XXXXXX")
trap 'rm -f "$hdr"' EXIT
secret() { aws secretsmanager get-secret-value --region "$REGION" --secret-id "$1" --query SecretString --output text; }
{
  printf 'DD-API-KEY: %s\n' "$(secret paynorte/datadog/api-key)"
  printf 'DD-APPLICATION-KEY: %s\n' "$(secret paynorte/datadog/app-key)"
  printf 'Content-Type: application/json\n'
} > "$hdr"
api="https://api.$SITE/api/v1/notebooks"
if [[ -s "$ID_FILE" ]]; then
  curl -sf --proto '=https' --tlsv1.2 -X PUT -H @"$hdr" --data-binary @"$NB" "$api/$(cat "$ID_FILE")" >/dev/null
  echo "notebook atualizado: https://app.$SITE/notebook/$(cat "$ID_FILE")"
else
  id=$(curl -sf --proto '=https' --tlsv1.2 -X POST -H @"$hdr" --data-binary @"$NB" "$api" | jq -r '.data.id')
  echo "$id" > "$ID_FILE"
  echo "notebook criado: https://app.$SITE/notebook/$id"
fi
