#!/usr/bin/env bash
# Evidências da Parte 1 no cluster: não-root, JVM x limite, Actuator e Swagger protegidos,
# mTLS com token vinculado ao certificado, NetworkPolicy e admissão bloqueando pod inseguro.
set -uo pipefail
NS=pix
CLUSTER=${CLUSTER:-paynorte}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ok()   { printf "  \033[32m✔\033[0m %s\n" "$*"; }
bad()  { printf "  \033[31m✘\033[0m %s\n" "$*"; }
step() { printf "\n\033[1m== %s ==\033[0m\n" "$*"; }

kubectl -n $NS rollout status deploy/pix-api --timeout=180s >/dev/null
# pod mais recente e em execução (evita pegar um pod antigo ainda terminando)
POD=$(kubectl -n $NS get pod -l app.kubernetes.io/name=pix-api --field-selector=status.phase=Running --sort-by=.metadata.creationTimestamp -o jsonpath="{.items[-1:].metadata.name}")

step "1. Pod e securityContext"
kubectl -n $NS get pod "$POD" -o wide
kubectl -n $NS get pod "$POD" -o jsonpath='{.spec.securityContext}{"\n"}{.spec.containers[0].securityContext}{"\n"}{.spec.containers[0].resources}{"\n"}'

step "2. Processo Java rodando sem root (visto do nó)"
docker exec "${CLUSTER}-control-plane" sh -c \
  'for p in /proc/[0-9]*; do if tr "\0" " " < $p/cmdline 2>/dev/null | grep -q "^/usr/bin/java .*pix-api.jar"; then echo "PID ${p#/proc/}: $(grep Uid $p/status)"; fi; done'

step "3. Sem shell dentro do container (distroless)"
if kubectl -n $NS exec "$POD" -- sh -c id >/dev/null 2>&1; then bad "shell disponível"; else ok "não há /bin/sh na imagem"; fi

step "4. JVM respeitando o limite de memória do container"
kubectl -n $NS logs "$POD" | grep -o 'runtime info: [^"]*' | head -1

step "5. Actuator"
kubectl -n $NS port-forward "pod/$POD" 18081:8081 >/dev/null 2>&1 & PF=$!; sleep 3
code=$(curl -s -o /dev/null -w '%{http_code}' localhost:18081/actuator/health/readiness); [[ "$code" = 200 ]] && ok "health público para probes -> $code" || bad "health -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' localhost:18081/actuator/info);   [[ "$code" = 401 ]] && ok "/actuator/info sem credencial -> $code" || bad "/actuator/info -> $code"
PASS=$(kubectl -n $NS get secret pix-api-actuator -o jsonpath='{.data.password}' | base64 -d)
code=$(curl -s -o /dev/null -w '%{http_code}' -u "actuator:$PASS" localhost:18081/actuator/env); [[ "$code" = 404 ]] && ok "/actuator/env não exposto -> $code" || bad "/actuator/env -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' localhost:18081/actuator/swagger-ui); [[ "$code" = 401 ]] && ok "Swagger sem credencial -> $code" || bad "Swagger sem credencial -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -u "actuator:$PASS" localhost:18081/actuator/openapi); [[ "$code" = 200 ]] && ok "OpenAPI com credencial (só na porta de gestão) -> $code" || bad "OpenAPI -> $code"
kill $PF 2>/dev/null; wait $PF 2>/dev/null

step "6. API: mTLS + token OAuth2 vinculado ao certificado (RFC 8705)"
M="$ROOT/.secrets/mtls"
TOKEN=$("$ROOT/scripts/issue-token.sh" psp-demo pix.keys.read 300 "$M/psp-demo.crt")
NOSCOPE=$("$ROOT/scripts/issue-token.sh" psp-demo payments.write 300 "$M/psp-demo.crt")
UNBOUND=$("$ROOT/scripts/issue-token.sh" psp-demo pix.keys.read 300)
kubectl -n $NS port-forward svc/pix-api 18443:443 >/dev/null 2>&1 & PF=$!; sleep 3
URL=https://localhost:18443/api/v1/pix/keys/12345678909
TLS=(--cacert "$M/ca.crt")
DEMO=(--cert "$M/psp-demo.crt" --key "$M/psp-demo.key")
OUTRO=(--cert "$M/psp-outro.crt" --key "$M/psp-outro.key")
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" -H "Authorization: Bearer $TOKEN" $URL); [[ "$code" = 401 ]] && ok "sem certificado de cliente -> $code" || bad "sem certificado -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' --http1.1 "http://localhost:18443/api/v1/pix/keys/12345678909"); [[ "$code" != 200 ]] && ok "HTTP sem TLS não é servido -> $code" || bad "HTTP puro -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" --tls-max 1.1 "${DEMO[@]}" $URL); [[ "$code" = 000 ]] && ok "TLS 1.1 recusado no handshake" || bad "TLS 1.1 -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" "${DEMO[@]}" $URL); [[ "$code" = 401 ]] && ok "certificado sem token -> $code" || bad "sem token -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" "${DEMO[@]}" -H "Authorization: Bearer $UNBOUND" $URL); [[ "$code" = 401 ]] && ok "token sem vínculo com certificado -> $code" || bad "token sem vínculo -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" "${OUTRO[@]}" -H "Authorization: Bearer $TOKEN" $URL); [[ "$code" = 401 ]] && ok "token ROUBADO usado com outro certificado válido -> $code" || bad "token roubado -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" "${DEMO[@]}" -H "Authorization: Bearer $NOSCOPE" $URL); [[ "$code" = 403 ]] && ok "token sem escopo pix.keys.read -> $code" || bad "sem escopo -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "${TLS[@]}" "${DEMO[@]}" -H "Authorization: Bearer $TOKEN" $URL); [[ "$code" = 200 ]] && ok "certificado + token vinculado -> $code (dados mascarados)" || bad "válido -> $code"
kill $PF 2>/dev/null; wait $PF 2>/dev/null

step "7. NetworkPolicy (o bloqueio é da rede: quem passa chega ao TLS e é recusado pela falta de certificado)"
kubectl apply -f "$ROOT/k8s/tests/clients.yaml" >/dev/null
for ns in pix-clients intruder; do
  name="np-test-$RANDOM"
  overrides=$(cat <<JSON
{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":100,"seccompProfile":{"type":"RuntimeDefault"}},
 "containers":[{"name":"$name","image":"curlimages/curl:${CURL_TAG:-8.23.0}",
  "args":["-sk","-o","/dev/null","-w","%{http_code}","--max-time","5","https://pix-api.pix.svc.cluster.local/api/v1/pix/keys/12345678909"],
  "securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}
JSON
)
  out=$(kubectl -n $ns run "$name" --rm -i --restart=Never --quiet --image="curlimages/curl:${CURL_TAG:-8.23.0}" \
        --overrides="$overrides" 2>/dev/null | tail -c 3)
  if [[ "$ns" = pix-clients ]]; then
    [[ "$out" = 401 ]] && ok "namespace autorizado ($ns) alcança a API -> HTTP $out (sem certificado)" || bad "namespace autorizado ($ns) -> '$out'"
  else
    [[ "$out" != 401 ]] && [[ "$out" != 200 ]] && ok "namespace NÃO autorizado ($ns) -> bloqueado na rede (HTTP '$out')" || bad "namespace não autorizado ($ns) alcançou a API -> $out"
  fi
done

step "8. Admissão — camada 1 (Pod Security Admission): pod root/privilegiado"
kubectl apply -f "$ROOT/k8s/tests/root-pod.yaml" 2>&1 | sed -E 's#error when creating "[^"]*": ##; s/^/  /' | head -4

step "9. Admissão — camada 2 (Kyverno): pod passa no PSA, mas viola regras PayNorte"
kubectl apply -f "$ROOT/k8s/tests/psa-ok-but-noncompliant-pod.yaml" 2>&1 | sed -E 's#error when creating "[^"]*": ##; s/^/  /' | head -12
echo
