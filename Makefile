# PayNorte · pix-api — atalhos locais que espelham o pipeline de CI.
# Uso rápido:  make ci-local  (todos os gates)  |  make up  (cluster + deploy)  |  make verify

SHELL        := /bin/bash
export JAVA_HOME ?= /opt/homebrew/opt/openjdk@21
CLUSTER      ?= paynorte
IMAGE        ?= pix-api
TAG          ?= 1.2.0

.PHONY: help
help: ## Lista os alvos
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk -F':.*?## ' '{printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

# ---------- Ambiente ----------
.PHONY: tools docker-up
tools: ## Verifica ferramentas instaladas
	@for t in java mvn docker kind kubectl helm trivy gitleaks kyverno hadolint terraform aws gh; do \
	  printf "%-10s" $$t; command -v $$t >/dev/null && echo "ok" || echo "FALTANDO"; done

docker-up: ## Sobe o runtime Docker (Colima)
	colima status >/dev/null 2>&1 || colima start --cpu 4 --memory 4 --disk 40 --vm-type vz

# ---------- Gates (iguais ao pipeline) ----------
.PHONY: build scan-secrets scan-deps scan-config image scan-image ci-local demo-vuln
build: ## Build + testes de segurança + SBOM
	cd app && mvn -B -ntp verify

scan-secrets: ## Gate: segredos no repositório (gitleaks)
	gitleaks dir . --redact --exit-code 1 --no-banner

scan-deps: ## Gate: CVE CRÍTICA corrigível nas dependências
	trivy fs --scanners vuln --severity HIGH,CRITICAL --skip-dirs app/target --quiet app
	trivy fs --scanners vuln --severity CRITICAL --ignore-unfixed --exit-code 1 --skip-dirs app/target --quiet app

scan-config: ## Gate: misconfig (Dockerfile/K8s/Terraform) + políticas Kyverno
	hadolint app/Dockerfile
	trivy config --severity HIGH,CRITICAL --skip-dirs k8s/tests --skip-dirs app/target --exit-code 1 --quiet .
	kubectl kustomize k8s/overlays/local > /tmp/pix-rendered.yaml
	kyverno apply k8s/policies/kyverno --resource /tmp/pix-rendered.yaml --values-file k8s/policies/kyverno-values.yaml
	@! kyverno apply k8s/policies/kyverno --resource k8s/tests/root-pod.yaml --values-file k8s/policies/kyverno-values.yaml >/dev/null 2>&1 \
	  && echo "OK: pod inseguro rejeitado pelas políticas"

image: ## Build da imagem endurecida
	docker buildx build --load -t $(IMAGE):$(TAG) --build-arg VERSION=$(TAG) \
	  --build-arg REVISION=$$(git rev-parse --short HEAD 2>/dev/null || echo local) app

scan-image: ## Gate: imagem não-root + CVE CRÍTICA corrigível
	@user=$$(docker inspect -f '{{.Config.User}}' $(IMAGE):$(TAG)); echo "USER=$$user"; \
	  case "$$user" in ""|root|0|0:*) echo "ERRO: imagem roda como root"; exit 1;; esac
	trivy image --scanners vuln --severity CRITICAL --ignore-unfixed --exit-code 1 --quiet $(IMAGE):$(TAG)

ci-local: scan-secrets build scan-deps scan-config image scan-image ## Roda todos os gates localmente
	@echo "Todos os gates passaram"

demo-vuln: ## DEMO: gate de SCA barrando Log4Shell (não altera o repo)
	./scripts/demo-vulnerable-dependency.sh

# ---------- Kubernetes local ----------
.PHONY: cluster-up policies secret token deploy up verify port-forward argocd down
cluster-up: ## Cria o cluster kind
	kind get clusters | grep -qx $(CLUSTER) || kind create cluster --config kind/cluster.yaml --wait 180s

policies: ## Instala Kyverno e aplica as políticas de admissão
	helm repo add kyverno https://kyverno.github.io/kyverno/ >/dev/null 2>&1 || true
	helm repo update kyverno >/dev/null
	helm upgrade --install kyverno kyverno/kyverno -n kyverno --create-namespace --wait --timeout 6m \
	  --set admissionController.replicas=1 --set backgroundController.enabled=false \
	  --set cleanupController.enabled=false --set reportsController.enabled=false
	kubectl apply -f k8s/policies/kyverno/

secret: ## Cria os Secrets (Actuator, chave pública JWT e certificados mTLS), fora do Git
	./scripts/create-local-secret.sh
	./scripts/jwt-dev-keys.sh
	./scripts/mtls-dev-certs.sh

token: ## Emite um JWT vinculado ao certificado do cliente: make token CLIENT=psp-demo
	@./scripts/issue-token.sh $${CLIENT:-psp-demo} pix.keys.read 300 .secrets/mtls/$${CLIENT:-psp-demo}.crt

deploy: ## Carrega a imagem no kind e aplica os manifests
	kind load docker-image $(IMAGE):$(TAG) --name $(CLUSTER)
	kubectl apply -k k8s/overlays/local
	kubectl -n pix rollout status deploy/pix-api --timeout=180s

up: docker-up cluster-up policies image secret deploy ## Tudo: cluster + Kyverno + imagem + deploy
	@echo "pix-api no ar. Rode: make verify"

verify: ## Evidências: não-root, JVM, Actuator/Swagger, mTLS, NetworkPolicy, admissão
	./scripts/verify-k8s.sh

port-forward: ## API em https://localhost:8443 (mTLS) e Swagger em http://localhost:8081/actuator/swagger-ui
	kubectl -n pix port-forward svc/pix-api 8443:443 & kubectl -n pix port-forward deploy/pix-api 8081:8081

argocd: ## (Opcional) Instala ArgoCD e cria a Application GitOps
	kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
	kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.3/manifests/install.yaml
	kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
	kubectl apply -f k8s/argocd/project.yaml -f k8s/argocd/application.yaml
	@echo "UI: kubectl -n argocd port-forward svc/argocd-server 9443:443  (usuário admin)"

down: ## Remove o cluster kind
	kind delete cluster --name $(CLUSTER)
