#!/usr/bin/env bash
# Liga o Datadog Agent no laboratório depois que a chave foi gravada no Secrets Manager
# (roda no nó via SSM Run Command; nenhuma porta aberta, nenhuma chave na linha de comando).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REGION=${AWS_REGION:-sa-east-1}
ID=$(terraform -chdir="$ROOT/infra/aws/terraform/lab" output -raw instance_id)
cmd=$(aws ssm send-command --region "$REGION" --instance-ids "$ID" --document-name AWS-RunShellScript \
  --comment "PayNorte: ligar Datadog Agent" --parameters 'commands=["/usr/local/bin/paynorte-datadog.sh"]' \
  --query Command.CommandId --output text)
aws ssm wait command-executed --region "$REGION" --command-id "$cmd" --instance-id "$ID" || true
aws ssm get-command-invocation --region "$REGION" --command-id "$cmd" --instance-id "$ID" \
  --query '[Status,StandardOutputContent]' --output text
