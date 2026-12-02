#!/usr/bin/env bash
# Laboratório: emite um JWT RS256 de teste (fluxo client credentials) para chamar a API.
# Uso: scripts/issue-token.sh [client_id] [scope] [validade_segundos]
#   scripts/issue-token.sh psp-banco-x pix.keys.read 300
# Em produção quem emite é o provedor de identidade; este script existe só para a demo.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KEY="$ROOT/.secrets/jwt-private.pem"
[ -f "$KEY" ] || { echo "Rode antes: scripts/jwt-dev-keys.sh" >&2; exit 1; }
CLIENT=${1:-psp-demo}
SCOPE=${2:-pix.keys.read}
TTL=${3:-300}
ISSUER=${JWT_ISSUER:-https://auth.paynorte.example}
AUDIENCE=${JWT_AUDIENCE:-pix-api}
NOW=$(date +%s)
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
HEADER=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
PAYLOAD=$(printf '{"iss":"%s","aud":"%s","sub":"%s","client_id":"%s","scope":"%s","iat":%d,"exp":%d}' \
  "$ISSUER" "$AUDIENCE" "$CLIENT" "$CLIENT" "$SCOPE" "$NOW" "$((NOW + TTL))" | b64url)
SIG=$(printf '%s.%s' "$HEADER" "$PAYLOAD" | openssl dgst -sha256 -sign "$KEY" -binary | b64url)
printf '%s.%s.%s\n' "$HEADER" "$PAYLOAD" "$SIG"
