#!/usr/bin/env bash
# Evidências da Parte 1 no cluster: não-root, JVM x limite, Actuator protegido,
# NetworkPolicy funcionando e admissão bloqueando pod inseguro.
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
code=$(curl -s -o /dev/null -w '%{http_code}' localhost:18081/actuator/health/readiness); [ "$code" = 200 ] && ok "health público para probes -> $code" || bad "health -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' localhost:18081/actuator/info);   [ "$code" = 401 ] && ok "/actuator/info sem credencial -> $code" || bad "/actuator/info -> $code"
PASS=$(kubectl -n $NS get secret pix-api-actuator -o jsonpath='{.data.password}' | base64 -d)
code=$(curl -s -o /dev/null -w '%{http_code}' -u "actuator:$PASS" localhost:18081/actuator/env); [ "$code" = 404 ] && ok "/actuator/env não exposto -> $code" || bad "/actuator/env -> $code"
kill $PF 2>/dev/null; wait $PF 2>/dev/null

step "6. API exige token OAuth2 (JWT)"
TOKEN=$("$ROOT/scripts/issue-token.sh" psp-demo pix.keys.read 300)
NOSCOPE=$("$ROOT/scripts/issue-token.sh" psp-demo payments.write 300)
kubectl -n $NS port-forward svc/pix-api 18080:80 >/dev/null 2>&1 & PF=$!; sleep 3
URL=localhost:18080/api/v1/pix/keys/12345678909
code=$(curl -s -o /dev/null -w '%{http_code}' $URL); [ "$code" = 401 ] && ok "sem token -> $code" || bad "sem token -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $NOSCOPE" $URL); [ "$code" = 403 ] && ok "token sem escopo pix.keys.read -> $code" || bad "sem escopo -> $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" $URL); [ "$code" = 200 ] && ok "token válido -> $code (dados mascarados)" || bad "token válido -> $code"
kill $PF 2>/dev/null; wait $PF 2>/dev/null

step "7. NetworkPolicy (com token válido: o bloqueio é da rede, não da autenticação)"
kubectl apply -f "$ROOT/k8s/tests/clients.yaml" >/dev/null
for ns in pix-clients intruder; do
  name="np-test-$RANDOM"
  overrides=$(cat <<JSON
{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":100,"seccompProfile":{"type":"RuntimeDefault"}},
 "containers":[{"name":"$name","image":"curlimages/curl:${CURL_TAG:-8.23.0}",
  "args":["-s","-o","/dev/null","-w","%{http_code}","--max-time","5","-H","Authorization: Bearer $TOKEN","http://pix-api.pix.svc.cluster.local/api/v1/pix/keys/12345678909"],
  "securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}
JSON
)
  out=$(kubectl -n $ns run "$name" --rm -i --restart=Never --quiet --image="curlimages/curl:${CURL_TAG:-8.23.0}" \
        --overrides="$overrides" 2>/dev/null | tail -c 3)
  if [ "$ns" = pix-clients ]; then
    [ "$out" = 200 ] && ok "namespace autorizado ($ns) -> HTTP $out" || bad "namespace autorizado ($ns) -> '$out'"
  else
    [ "$out" != 200 ] && ok "namespace NÃO autorizado ($ns) -> bloqueado (timeout, HTTP '$out')" || bad "namespace não autorizado ($ns) acessou! -> $out"
  fi
done

step "8. Admissão — camada 1 (Pod Security Admission): pod root/privilegiado"
kubectl apply -f "$ROOT/k8s/tests/root-pod.yaml" 2>&1 | sed -E 's#error when creating "[^"]*": ##; s/^/  /' | head -4

step "9. Admissão — camada 2 (Kyverno): pod passa no PSA, mas viola regras PayNorte"
kubectl apply -f "$ROOT/k8s/tests/psa-ok-but-noncompliant-pod.yaml" 2>&1 | sed -E 's#error when creating "[^"]*": ##; s/^/  /' | head -12
echo
