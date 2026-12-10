#!/usr/bin/env bash
# Laboratório: emite um JWT RS256 de teste (fluxo client credentials) para chamar a API.
# Uso: scripts/issue-token.sh [client_id] [scope] [validade_segundos] [certificado_cliente.crt]
#   scripts/issue-token.sh psp-demo pix.keys.read 300 .secrets/mtls/psp-demo.crt
# Com certificado, o token sai VINCULADO a ele (RFC 8705, claim cnf.x5t#S256): sem a chave
# privada do certificado o token não serve. A API com mTLS só aceita tokens vinculados.
# Em produção quem emite é o provedor de identidade; este script existe só para a demo.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KEY="$ROOT/.secrets/jwt-private.pem"
[[ -f "$KEY" ]] || { echo "Rode antes: scripts/jwt-dev-keys.sh" >&2; exit 1; }
CLIENT=${1:-psp-demo}
SCOPE=${2:-pix.keys.read}
TTL=${3:-300}
CERT=${4:-}
ISSUER=${JWT_ISSUER:-https://auth.paynorte.example}
AUDIENCE=${JWT_AUDIENCE:-pix-api}
NOW=$(date +%s)
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
HEADER=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
CNF=""
if [[ -n "$CERT" ]]; then
  X5T=$(openssl x509 -in "$CERT" -outform DER | openssl dgst -sha256 -binary | b64url)
  CNF=$(printf ',"cnf":{"x5t#S256":"%s"}' "$X5T")
fi
PAYLOAD=$(printf '{"iss":"%s","aud":"%s","sub":"%s","client_id":"%s","scope":"%s","iat":%d,"exp":%d%s}' \
  "$ISSUER" "$AUDIENCE" "$CLIENT" "$CLIENT" "$SCOPE" "$NOW" "$((NOW + TTL))" "$CNF" | b64url)
SIG=$(printf '%s.%s' "$HEADER" "$PAYLOAD" | openssl dgst -sha256 -sign "$KEY" -binary | b64url)
printf '%s.%s.%s\n' "$HEADER" "$PAYLOAD" "$SIG"
