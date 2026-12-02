#!/usr/bin/env bash
# Laboratório: gera o par de chaves RSA que assina os tokens de teste da API.
# A chave PRIVADA fica em .secrets/ (ignorado pelo Git) e nunca vai para o cluster;
# a chave PÚBLICA vira o Secret pix-api-jwt, montado no pod para validar os tokens.
# Em produção a chave pública vem do provedor de identidade (JWKS), não deste script.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIR="$ROOT/.secrets"
NS=${NS:-pix}
mkdir -p "$DIR" && chmod 700 "$DIR"
if [ ! -f "$DIR/jwt-private.pem" ]; then
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$DIR/jwt-private.pem" 2>/dev/null
  chmod 600 "$DIR/jwt-private.pem"
  echo "Par de chaves gerado em .secrets/"
fi
openssl pkey -in "$DIR/jwt-private.pem" -pubout -out "$DIR/jwt-public.pem"
if command -v kubectl >/dev/null && kubectl cluster-info >/dev/null 2>&1; then
  kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
  kubectl -n "$NS" create secret generic pix-api-jwt --from-file=public.pem="$DIR/jwt-public.pem" \
    --dry-run=client -o yaml | kubectl apply -f -
fi
