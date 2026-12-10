# Teste do WAF pela internet com GoTestWAF

O [GoTestWAF](https://github.com/wallarm/gotestwaf) (Wallarm, open source) envia centenas de
ataques conhecidos (SQLi, XSS, NoSQLi, injeção de comando, path traversal, SSTI, CRLF, Log4Shell
etc.), em vários lugares do pedido (caminho, parâmetro, cabeçalho, corpo JSON/XML/formulário) e
com codificações diferentes (URL, Base64, Unicode), e mede o que o WAF bloqueia.

## Alvo

Rota pública de demonstração do laboratório (`infra/aws/terraform/lab/public.tf`, ligada com
`public_demo_enabled = true`): ALB público com Web ACL própria, criada pelo **mesmo módulo** e com
as **mesmas regras** da Web ACL do ALB interno. A API continua exigindo token OAuth2.

## Como rodar

```bash
URL=$(terraform -chdir=infra/aws/terraform/lab output -raw public_url | sed 's#12345678909$##')
docker run --rm -v "$PWD/reports:/app/reports" wallarm/gotestwaf:0.5.8 --url "$URL" \
  --noEmailReport --blockStatusCodes 403 --passStatusCodes 200,401,404 \
  --addHeader "User-Agent: PayNorte-PSP-SDK/1.0" --workers 3 --reportFormat json
```

- `User-Agent` de SDK legítimo: sem ele a regra de User-Agent bloquearia tudo e o teste não
  mediria a detecção de payload.
- **Bloqueado** = 403 do WAF. **Passou** = chegou à API (401 sem token, 404 rota).
- O certificado do laboratório é autoassinado; o GoTestWAF não valida TLS por padrão.

## Resultado (10/12/2026)

| Rodada | Ataques bloqueados | Passaram pelo WAF | Observação |
|---|---|---|---|
| 1 | 622 de 670 (92,84%) | 48 | Todos no **caminho** da chave, com payload em **Base64** (ex.: `DQpRVUlUDQo`). A regex da rota aceitava qualquer `[A-Za-z0-9@._%+-]`. A API recusou todos com 401 (sem token), mas o WAF deveria ter barrado |
| 2 | **674 de 674 (100%)** | 0 | Modelo positivo apertado aos formatos de chave Pix da própria API (`PixKeyType.java`): CPF, CNPJ, celular `+55`, e-mail e chave aleatória |

Testes funcionais depois do ajuste: as chaves válidas em todos os formatos (inclusive `+` e `@`
codificados) passam pelo WAF; pelo ALB interno, uma consulta legítima com mTLS e token volta
mascarada (200), e uma chave inexistente volta 404 da própria API.

**"True negative" de 0%:** o GoTestWAF manda 141 textos benignos em parâmetro de URL e em
formulários, e o WAF bloqueia todos. Isso não é falso positivo em tráfego real: a API Pix só aceita
`GET /api/v1/pix/keys/{chave}` e não tem parâmetro nem formulário. O modelo positivo bloqueia o que a
API não oferece. Numa aplicação web genérica essa métrica importaria; aqui ela confirma o desenho.

**Quem bloqueou (logs do WAF na janela da rodada 1, valores aproximados):** modelo positivo da
rota (`allow-only-key-lookup`) cerca de 500, OWASP gerenciado da AWS (`aws-common`) cerca de 260, entradas maliciosas conhecidas, como Log4Shell
(`aws-known-bad-inputs`), e regras de User-Agent.

## Cabeçalho de mTLS forjado

Na rota pública não há mTLS. O ataque testado foi um cabeçalho `X-Amzn-Mtls-Clientcert-Leaf` com o
certificado **verdadeiro** do cliente mais um token válido roubado. Resultado: 401, "certificado de
cliente obrigatório". O ALB descarta os cabeçalhos `X-Amzn-Mtls-*` enviados pelo cliente, e nem o
WAF nem a API os recebem. A Web ACL pública tem ainda a regra `block-spoofed-mtls-header` como
segunda camada.

## Lição

O teste automatizado contra o WAF real achou uma brecha que a revisão das regras não tinha achado.
Vira rotina: GoTestWAF a cada mudança no módulo `modules/waf` e antes de cada auditoria (evidência de
eficácia do controle, não só de configuração).
