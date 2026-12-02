# Roteiro da demonstração (15 min)

**Antes de entrar na sala (T-30 min):** `make docker-up && make up && make verify` — tudo verde.
Abra em abas: o [PR #1 `demo/log4shell`](https://github.com/alphadevglobal/paynorte-devsecops/pull/1)
(check vermelho), a [última execução verde da `main`](https://github.com/alphadevglobal/paynorte-devsecops/actions/workflows/ci-devsecops.yml?query=branch%3Amain),
e dois terminais na raiz do repositório. Plano B para cada bloco: `make demo-vuln`
(offline) e os slides 8–10 da apresentação.

## 0:00–1:00 · Contexto
Mostrar o diagrama do pipeline. "Cada problema do case virou um gate automático ou uma política."

## 1:00–5:00 · Demo 1 — pipeline falhando com vulnerabilidade
1. GitHub → PR **demo/log4shell**: o diff adiciona `log4j-core 2.14.1`.
2. Checks → job **4 · SCA** vermelho → tabela com **CVE-2021-44228 (CRITICAL)**.
3. Destacar: o job **6 · Imagem** nem rodou (`needs:`) — nada vulnerável chega ao registry.
4. Mostrar a `main` verde: SBOM gerado, imagem assinada, publicada por digest.
5. Plano B / reforço local: `make demo-vuln`.

> Mensagem executiva: "o crítico é barrado na porta; o resto é medido e entra em prazo."

## 5:00–9:00 · Demo 2 — imagem endurecida, sem root
```bash
docker inspect -f '{{.Config.User}}' pix-api:1.1.0          # 65532:65532
docker run --rm -d --name demo --memory 512m -e LOG_FORMAT= -v "$PWD/.secrets/jwt-public.pem:/etc/pix-api/jwt/public.pem:ro" -p 18090:8080 pix-api:1.1.0
docker logs demo | grep "runtime info"                       # user=nonroot maxHeap=360MB containerLimit=512MB
curl -s -o /dev/null -w '%{http_code}\n' localhost:18090/api/v1/pix/keys/12345678909          # 401 sem token
curl -s -H "Authorization: Bearer $(make -s token)" localhost:18090/api/v1/pix/keys/12345678909   # 200 mascarado
docker exec demo sh                                          # falha: não existe shell
docker rm -f demo
```
Abrir `app/Dockerfile` e apontar: multi-stage, distroless por digest, `USER 65532`,
`MaxRAMPercentage=70` (por que isso resolve o OOMKilled).

## 9:00–14:00 · Demo 3 — aplicação no Kubernetes
```bash
kubectl -n pix get pods,svc,networkpolicy
make verify
```
Narrar cada bloco do `verify`: securityContext + limits, processo com UID 65532 visto do nó,
heap x limite, Actuator 401/404, API com JWT (sem token 401, sem escopo 403, válido 200), NetworkPolicy (pix-clients 200 × intruder bloqueado),
admissão em duas camadas (PSA recusa root; Kyverno recusa `:latest`/sem limits).

Opcional (se sobrar tempo): `make argocd` e mostrar o selfHeal desfazendo um `kubectl scale`.

## 14:00–15:00 · Ponte para a Parte 2
"O mesmo pipeline publica no ECR via OIDC — sem chave — e tudo que vimos vira evidência de auditoria."
