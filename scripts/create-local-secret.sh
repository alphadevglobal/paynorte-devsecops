#!/usr/bin/env bash
# Cria o Secret do Actuator direto no cluster, com senha aleatória.
# O valor NUNCA vai para o Git. Na AWS, quem cria este Secret é o External Secrets
# Operator a partir do AWS Secrets Manager (k8s/aws-reference/external-secret.yaml).
set -euo pipefail
NS=${NS:-pix}
PASS=$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
kubectl -n "$NS" create secret generic pix-api-actuator \
  --from-literal=username=actuator \
  --from-literal=password="$PASS" \
  --dry-run=client -o yaml | kubectl apply -f -
echo "Secret pix-api-actuator criado/atualizado em '$NS'."
echo "Para ler a senha (somente demo local):"
echo "  kubectl -n $NS get secret pix-api-actuator -o jsonpath='{.data.password}' | base64 -d"
