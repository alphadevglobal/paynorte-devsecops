# Transações Pix simuladas no laboratório

Para o Datadog mostrar a API funcionando como num dia real, um simulador de PSPs gera consultas e
pagamentos o tempo todo. O simulador passa pelo **mesmo caminho de um cliente real**: ALB interno,
WAF, mTLS com certificado da CA PayNorte e token vinculado ao certificado.

## Pagamento na API

`POST /api/v1/pix/payments` (escopo `pix.payments.write`, cabeçalho `Idempotency-Key`):

| Situação | Resposta | Resultado no log (`@outcome`) |
|---|---|---|
| Chave existe, valor dentro dos limites | 201, `endToEndId`, recebedor mascarado | `SETTLED` |
| A partir de R$ 10 mil | 202, retido para análise antifraude | `HELD_FOR_REVIEW` |
| Acima de R$ 50 mil por transação | 422 | `LIMIT_EXCEEDED` |
| Acima de R$ 1 mil entre 20h e 6h | 422 | `NIGHT_LIMIT_EXCEEDED` |
| Chave inexistente | 422 | `KEY_NOT_FOUND` |
| Mesma `Idempotency-Key` e mesmo pagamento | mesma resposta, sem pagar de novo | `REPLAYED` |
| Mesma `Idempotency-Key` com outro valor | 409 | `IDEMPOTENCY_CONFLICT` |

- **Limites:** são valores de laboratório no espírito das regras do Banco Central (limite noturno
  e antifraude). Ficam em `pix.payments.*` no `application.yaml`.
- **Diretório de chaves:** o pagamento consulta o mesmo diretório da consulta de chave e cobra do
  mesmo token bucket. Tentar pagar para chaves inexistentes em volume também é varredura.
- **Log de auditoria:** sem PII. Leva `client_id`, `key_type`, `key_hash`, `amount`, `outcome`,
  `end_to_end_id` e `duration_ms`.
- **WAF:** aceita `POST` só exatamente na rota de pagamento, com corpo de até 1 KB.

## Simulador (`k8s/simulador`)

O simulador é um CronJob a cada 5 minutos que roda cerca de 4,5 minutos (imagem oficial do `curl`,
sem root, fixada por digest). Ele é entregue pelo ArgoCD, como o resto do cluster.

- **PSPs legítimos:** `psp-banco-norte`, `psp-coop-sul` e `psp-fintech-x` consultam chaves (85%
  existentes) e pagam cerca de 75% das encontradas.
- **Valores com cauda longa:**
  - 70% entre R$ 5 e R$ 155;
  - 25% até R$ 3 mil;
  - 4% retidos pela antifraude;
  - 1% acima do limite.
- **Retentativas:** 5% dos pagamentos repetem a `Idempotency-Key` (simula retentativa de rede). O
  log mostra `REPLAYED` e o pagamento não acontece duas vezes.
- **Ataque:** metade das execuções tem uma rajada do `psp-suspeito`, que consulta 10 CPFs
  inexistentes seguidos. O resultado é 404 e depois 429 (token bucket), e o monitor de bloqueio
  dispara.
- **Limite do WAF:** todo o tráfego sai do mesmo nó, então o volume fica abaixo do rate limit de
  100 consultas a cada 5 minutos por IP.

**Credenciais:** a chave que assina os tokens **não vai para o cluster**.

- Cada PSP simulado tem um certificado próprio e um token já emitido, vinculado ao certificado
  (RFC 8705) e válido por 7 dias. Sem a chave privada do certificado, o token não serve.
- O material passa pelo Secrets Manager (`paynorte/lab/pix-simulador`), que só o nó consegue ler, e
  vira um Secret do Kubernetes.
- Nada aparece em parâmetro de comando, na saída ou no Git.

```bash
AWS_PROFILE=paynorte-workload scripts/lab-simulador.sh segredos   # emite ou renova certificados e tokens
AWS_PROFILE=paynorte-workload scripts/lab-simulador.sh            # entrega ao ArgoCD (manifesto da main)
AWS_PROFILE=paynorte-workload scripts/lab-simulador.sh status     # resumo da última execução
```

## O que o simulador achou

Na primeira hora, todas as consultas do simulador levaram 429 do WAF. A regra "origem fora do
Brasil" (limite de 50 em 5 minutos) tratava o IP privado da VPC como estrangeiro, porque IP privado
não tem país. Em produção, o tráfego do Pix chega pela RSFN, que também é rede privada, então os
PSPs legítimos seriam limitados no primeiro pico.

**Correção:** um IP set de redes privadas (RFC 1918) saiu dessa regra. Os outros rate limits
continuam valendo para essas redes.

## No Datadog

**Painel "PayNorte · Pix · Transações em tempo real"** (`observability/datadog/dashboard-pix-transacoes.json`):

- pagamentos liquidados;
- volume em R$;
- taxa de aprovação;
- latência p95;
- resultados ao longo do tempo;
- volume por PSP;
- recusas por motivo;
- retentativas idempotentes;
- lista das últimas transações.

Volume e latência vêm de métricas geradas a partir dos logs (`pix.payment.amount` e
`pix.payment.duration`, em `infra/aws/terraform/datadog/transacoes.tf`).

**Monitores:**

- pagamentos para chaves inexistentes por cliente (varredura pelo pagamento);
- pico de pagamentos retidos pela antifraude.

**Notebook de investigação:** ganhou três seções.

- **Pagamentos do período:** inclui o `endToEndId`, usado para pedir devolução pelo MED.
- **Tipo de ataque e caminhos no WAF.**
- **Alertas do Falco:** responde se o atacante chegou ao container.

## Em produção

- **Origem dos pagamentos:** vêm do SPI e dos canais da PayNorte, não de um simulador.
- **Token:** é emitido pelo provedor de identidade no fluxo client credentials, com validade de
  minutos.
- **Idempotência:** fica em banco com TTL, não em memória.
- **Antifraude:** é um motor dedicado, consultado antes da liquidação.
