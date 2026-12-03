# Roteiro da demonstração (15 min)

**Antes de entrar na sala (T-30 min):**

```bash
make docker-up && make up && make verify                     # tudo verde no kind
AWS_PROFILE=paynorte-workload scripts/lab-tunnel.sh argocd   # terminal 2: UI do ArgoCD (https://localhost:9443)
AWS_PROFILE=paynorte-workload scripts/lab-tunnel.sh api      # terminal 3: API na AWS via ALB + WAF
```

Abra em abas: o [PR #1 `demo/log4shell`](https://github.com/alphadevglobal/paynorte-devsecops/pull/1)
(check vermelho), a [última execução verde da `main`](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml?query=branch%3Amain),
o [SonarQube Cloud](https://sonarcloud.io/project/overview?id=alphadevglobal_paynorte-devsecops) e o
dashboard do Datadog. Plano B para cada bloco: `make demo-vuln` (offline) e os slides da demo.

## 0:00–1:00 · Contexto
Diagrama do pipeline. "Cada problema do case virou um gate automático ou uma política."

## 1:00–4:00 · Demo 1 — pipeline falhando com vulnerabilidade
1. PR **demo/log4shell**: o diff adiciona `log4j-core 2.14.1`.
2. Checks → job **4 · SCA** vermelho → **CVE-2021-44228 (CRITICAL)**.
3. O job **6 · Imagem** nem rodou (`needs:`): nada vulnerável chega ao registry.
4. `main` verde: SAST, DAST autenticado (resumo do job 7 com as consultas que chegaram à API),
   quality gate do Sonar, SBOM, imagem assinada.

> "O crítico é barrado na porta; o resto é medido e entra em prazo."

## 4:00–7:00 · Demo 2 — imagem endurecida, sem root
```bash
docker inspect -f '{{.Config.User}}' pix-api:1.2.0          # 65532:65532
docker run --rm -d --name demo --memory 512m -e LOG_FORMAT= -v "$PWD/.secrets/jwt-public.pem:/etc/pix-api/jwt/public.pem:ro" -p 18090:8080 pix-api:1.2.0
docker logs demo | grep "runtime info"                       # user=nonroot maxHeap=360MB containerLimit=512MB
curl -s -o /dev/null -w '%{http_code}\n' localhost:18090/api/v1/pix/keys/12345678909                     # 401 sem token
curl -s -H "Authorization: Bearer $(./scripts/issue-token.sh psp-demo)" localhost:18090/api/v1/pix/keys/12345678909   # 200 mascarado
docker exec demo sh                                          # falha: não existe shell
docker rm -f demo
```
(Sem o perfil `mtls`, o container sobe só com JWT; no Kubernetes e na AWS o mTLS é obrigatório.)
Apontar no `app/Dockerfile`: multi-stage, distroless por digest, `USER 65532`, `MaxRAMPercentage=70`.

## 7:00–11:00 · Demo 3 — Kubernetes: mTLS, rede e admissão
```bash
kubectl -n pix get pods,svc,networkpolicy
make verify
```
Narrar: securityContext e limits; processo UID 65532 visto do nó; Actuator e Swagger com
credencial; **mTLS** (sem certificado 401, TLS 1.1 recusado, **token roubado usado com outro
certificado válido 401**, token vinculado 200); NetworkPolicy; admissão em duas camadas.

## 11:00–14:30 · Demo 4 — AWS: ArgoCD, WAF e mTLS no ALB
1. **ArgoCD** (https://localhost:9443): app `pix-api-aws` Synced/Healthy, origem `k8s/overlays/aws`
   na `main`, imagem por digest. "Promover versão é um PR que troca o digest."
2. **WAF segurando automação** (alavanca de incidente em `block` no laboratório):
```bash
M=.secrets/mtls; R=(--resolve pix-api.lab.paynorte.internal:8443:127.0.0.1 --cacert $M/ca.crt)
U=https://pix-api.lab.paynorte.internal:8443/api/v1/pix/keys/12345678909
curl -s "${R[@]}" --cert $M/psp-demo.crt --key $M/psp-demo.key -H "Authorization: Bearer $(make -s token)" $U   # 403 do WAF: User-Agent curl
curl -s "${R[@]}" -A "PayNorte-PSP-SDK/1.0" $U                                    # handshake recusado: sem certificado de cliente
curl -s "${R[@]}" -A "PayNorte-PSP-SDK/1.0" --cert $M/psp-demo.crt --key $M/psp-demo.key \
  -H "Authorization: Bearer $(make -s token)" $U                                  # 200 mascarado
```
3. **Datadog**: dashboard (bloqueios por regra, consultas por resultado) e o notebook de
   investigação com as seções de um incidente real.
4. **Console AWS** (se pedirem): WAF, ALB com mTLS, AWS Backup, IAM sem chave, SCP e trilha —
   links em `docs/roteiro-console-aws.md`. **Runtime:** `scripts/lab-falco.sh teste` mostra o
   alerta do Falco chegando ao Datadog.

## 14:30–15:00 · Ponte para a Parte 2
"Tudo isso vira evidência de auditoria e está mapeado ao Manual de Segurança do Pix do BCB."
