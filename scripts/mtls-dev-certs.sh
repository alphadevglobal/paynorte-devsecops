#!/usr/bin/env bash
# Laboratório: CA de teste da PayNorte + certificado do servidor (pix-api) + certificados de
# clientes (PSPs). Tudo em .secrets/mtls (ignorado pelo Git).
# Produção: certificados de ICP-Brasil/AC privada em HSM ou ACM PCA, emitidos por cert-manager.
# Uso: scripts/mtls-dev-certs.sh [cliente ...]   (padrão: psp-demo psp-outro)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIR="$ROOT/.secrets/mtls"
NS=${NS:-pix}
DAYS=${DAYS:-90}
mkdir -p "$DIR" && chmod 700 "$DIR"
cd "$DIR"

if [[ ! -f ca.key ]]; then
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out ca.key 2>/dev/null
  openssl req -x509 -new -key ca.key -sha256 -days 365 -subj "/O=PayNorte Lab/CN=PayNorte Lab mTLS CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" -addext "keyUsage=critical,keyCertSign,cRLSign" -out ca.crt
  echo "CA de laboratório criada"
fi

issue() { # nome  uso  SANs
  local name=$1 usage=$2 san=${3:-}
  [[ -f "$name.crt" ]] && return
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$name.key" 2>/dev/null
  openssl req -new -key "$name.key" -subj "/O=PayNorte Lab/CN=$name" -out "$name.csr"
  {
    echo "basicConstraints=critical,CA:FALSE"
    echo "keyUsage=critical,digitalSignature,keyEncipherment"
    echo "extendedKeyUsage=$usage"
    [[ -n "$san" ]] && echo "subjectAltName=$san"
  } > "$name.ext"
  openssl x509 -req -in "$name.csr" -CA ca.crt -CAkey ca.key -CAcreateserial -days "$DAYS" -sha256 \
    -extfile "$name.ext" -out "$name.crt" 2>/dev/null
  rm -f "$name.csr" "$name.ext"
  chmod 600 "$name.key"
  echo "certificado emitido: $name ($usage)"
}

issue pix-api serverAuth "DNS:localhost,IP:127.0.0.1,DNS:pix-api,DNS:pix-api.pix,DNS:pix-api.pix.svc,DNS:pix-api.pix.svc.cluster.local,DNS:pix-api.lab.paynorte.internal"
for c in "${@:-psp-demo psp-outro}"; do for n in $c; do issue "$n" clientAuth; done; done

if command -v kubectl >/dev/null && kubectl cluster-info >/dev/null 2>&1; then
  kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
  # Secret com os arquivos (nomes de arquivo, não valores)
  kubectl -n "$NS" create secret generic pix-api-tls \
    --from-file="tls.crt=$DIR/pix-api.crt" \
    --from-file="tls.key=$DIR/pix-api.key" \
    --from-file="ca.crt=$DIR/ca.crt" \
    --dry-run=client -o yaml | kubectl apply -f -
fi
