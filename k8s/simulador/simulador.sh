#!/bin/sh
# Simulador de PSPs: gera tráfego Pix realista contra a API pelo MESMO caminho de um cliente real
# (ALB interno -> WAF -> mTLS -> token vinculado ao certificado). Alimenta o painel do Datadog.
#
# A cada execução (CronJob a cada 5 min, ~4,5 min de duração):
#   - três PSPs legítimos consultam chaves (85% existentes) e pagam ~75% das encontradas;
#   - valores com cauda longa: a maioria baixa, alguns retidos para antifraude, raros acima do limite;
#   - 5% dos pagamentos repetem a Idempotency-Key (retentativa de rede: não pode pagar em dobro);
#   - metade das execuções tem uma rajada de enumeração do "psp-suspeito" (404 e depois 429).
# Fica abaixo do rate limit do WAF por IP (100 consultas em 5 min): todo o tráfego sai do mesmo nó.
set -u
S=/etc/simulador
H=pix-api.lab.paynorte.internal
ALB=$(cat "$S/alb-host")
END=$(( $(date +%s) + ${DURATION:-270} ))
UA="PayNorte-PSP-SDK/1.0"
PSPS="psp-banco-norte psp-coop-sul psp-fintech-x"
KEYS="12345678909 maria.souza@example.com +5585999990000 11222333000181 7d9f0c2e-4b1a-4c3d-9e8f-0a1b2c3d4e5f"

rnd() { echo $(( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % $1 )); }
pick() { n=$(echo "$1" | wc -w); i=$(( $(rnd "$n") + 1 )); echo "$1" | tr ' ' '\n' | sed -n "${i}p"; }
uuid() { cat /proc/sys/kernel/random/uuid; }
fake_cpf() { printf '%05d%06d' "$(rnd 99999)" "$(rnd 999999)"; }
urlkey() { echo "$1" | sed 's/+/%2B/'; }

amount() { # centavos -> reais com duas casas
  r=$(rnd 1000)
  if   [ "$r" -lt 700 ]; then c=$(( 500 + $(rnd 15000) ))        # R$ 5 a 155
  elif [ "$r" -lt 950 ]; then c=$(( 15000 + $(rnd 285000) ))     # R$ 150 a 3.000
  elif [ "$r" -lt 990 ]; then c=$(( 1000000 + $(rnd 3000000) ))  # R$ 10 mil a 40 mil: antifraude
  else                        c=$(( 6000000 + $(rnd 2000000) ))  # acima do limite por transação
  fi
  printf '%d.%02d' $(( c / 100 )) $(( c % 100 ))
}

call() { # psp método caminho [corpo] [idempotency-key]
  psp=$1; method=$2; path=$3; body=${4:-}; idem=${5:-}
  set -- -s -o /dev/null -w '%{http_code}' --max-time 10 --connect-to "$H:443:$ALB:443" \
    --cacert "$S/ca.crt" --cert "$S/$psp.crt" --key "$S/$psp.key" -A "$UA" \
    -H "Authorization: Bearer $(cat "$S/$psp.token")" -X "$method"
  [ -n "$body" ] && set -- "$@" -H 'Content-Type: application/json' -H "Idempotency-Key: $idem" --data "$body"
  curl "$@" "https://$H$path"
}

lookups=0; payments=0; summary=""
count() { summary="$summary $1"; }

burst_at=-1
[ "$(rnd 2)" -eq 0 ] && burst_at=$(( $(date +%s) + 30 + $(rnd 180) ))

while [ "$(date +%s)" -lt "$END" ]; do
  if [ "$burst_at" -gt 0 ] && [ "$(date +%s)" -ge "$burst_at" ]; then
    for _ in 1 2 3 4 5 6 7 8 9 10; do count "enum:$(call psp-suspeito GET "/api/v1/pix/keys/$(fake_cpf)")"; lookups=$((lookups+1)); done
    burst_at=-1
  fi

  psp=$(pick "$PSPS")
  if [ "$(rnd 100)" -lt 85 ]; then key=$(pick "$KEYS"); else key=$(fake_cpf); fi
  st=$(call "$psp" GET "/api/v1/pix/keys/$(urlkey "$key")"); lookups=$((lookups+1)); count "lookup:$st"

  if [ "$st" = "200" ] && [ "$(rnd 100)" -lt 75 ]; then
    idem=$(uuid)
    body="{\"key\":\"$key\",\"amount\":$(amount),\"description\":\"simulador\"}"
    count "pay:$(call "$psp" POST /api/v1/pix/payments "$body" "$idem")"; payments=$((payments+1))
    if [ "$(rnd 100)" -lt 5 ]; then count "replay:$(call "$psp" POST /api/v1/pix/payments "$body" "$idem")"; fi
  elif [ "$st" = "404" ] && [ "$(rnd 100)" -lt 20 ]; then
    # pagamento direto para chave inexistente (cliente sem consulta prévia): 422
    count "pay:$(call "$psp" POST /api/v1/pix/payments "{\"key\":\"$key\",\"amount\":10.00}" "$(uuid)")"; payments=$((payments+1))
  fi
  sleep $(( 4 + $(rnd 3) ))
done

echo "consultas=$lookups pagamentos=$payments"
echo "$summary" | tr ' ' '\n' | grep . | sort | uniq -c
