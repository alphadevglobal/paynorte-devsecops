# Plano de resposta a incidentes — PayNorte

Acervo que a auditoria e o Banco Central pedem: **plano**, **cenários**, **playbooks** e
**registros**. Ele responde a três exigências da política de segurança cibernética de instituição
de pagamento (Resolução BCB nº 85/2021, alterada pela 538/2025):

- registrar, analisar a causa e o impacto e controlar os efeitos de incidentes relevantes, inclusive
  com informações recebidas de prestadores de serviço;
- elaborar cenários de incidentes considerados nos testes de continuidade de negócios;
- manter plano de ação e de resposta a incidentes, revisado periodicamente, com relatório anual à
  diretoria e documentação à disposição do Banco Central.

Também atende ao Manual de Segurança do Pix (vol. II): SOC 24x7 com plano de resposta (item 1.1d) e
guarda de registros de incidentes por 10 anos (7.4b). Compliance valida este mapeamento na semana 1.

## Papéis

| Papel | Quem | Responsabilidade |
|---|---|---|
| Incident commander (IC) | SRE de plantão | Conduz, decide contenção, abre o canal `#inc-AAAAMMDD-nome` |
| Segurança | DevSecOps | Investigação, IoCs, evidências, notebook do Datadog |
| Dono do serviço | Tech lead da squad | Correção e recuperação |
| Comunicação | Diretor + Compliance/DPO | BCB, ANPD, clientes e parceiros |

## Severidade

| Sev | Critério | Resposta |
|---|---|---|
| **SEV1** | Pix indisponível, dado pessoal exposto, credencial de produção comprometida | IC em 15 min, diretoria avisada em 30 min, avaliação de comunicação ao BCB/ANPD |
| **SEV2** | Ataque em andamento contido pelos controles, degradação parcial | IC em 30 min |
| **SEV3** | Tentativa bloqueada, sem impacto | Ticket, revisão no rito semanal |

## Matriz de cenários

Cada cenário tem playbook, detecção automática e exercício. Os cenários entram nos testes de
continuidade de negócios.

| # | Cenário | Detecção | Playbook | Exercício |
|---|---|---|---|---|
| C1 | Bots e enumeração de chaves Pix | WAF (rate e UA), monitor Datadog de enumeração por cliente | [PB-01](../runbook-incidente-pix.md) | Tabletop trimestral |
| C2 | Credencial ou segredo vazado (chave AWS, token, certificado de cliente) | gitleaks, GuardDuty, alarme de criação de chave e uso da raiz | [PB-02](pb-02-credencial-vazada.md) | Simulação semestral (chave canário) |
| C3 | Vulnerabilidade crítica explorável em produção (ex.: Log4Shell) | SCA/Trivy, Inspector, aviso de fornecedor | [PB-03](pb-03-vulnerabilidade-critica.md) | Drill semestral |
| C4 | Comportamento suspeito em container (shell, leitura de segredo, binário novo) | Falco no cluster → Datadog; GuardDuty Runtime | [PB-04](pb-04-runtime-container.md) | Teste mensal com evento sintético |
| C5 | Vazamento de dado pessoal (LGPD) | Logs de acesso, DLP, aviso externo | [PB-05](pb-05-vazamento-dados.md) | Tabletop anual com DPO |
| C6 | Indisponibilidade da API Pix (DDoS, falha de dependência) | Monitor "API sem alvo saudável", Shield, ALB 5xx | [PB-06](pb-06-indisponibilidade-pix.md) | Teste de continuidade semestral |

## Ciclo de cada incidente

1. **Registrar**: ticket com horário em UTC, severidade, IC.
2. **Investigar**: duplicar o notebook "Investigação" no Datadog (`observability/datadog/`).
3. **Conter → erradicar → recuperar**: seguir o playbook do cenário.
4. **Preservar evidências**: exportar logs da janela para S3 com Object Lock (10 anos para incidentes Pix).
5. **Comunicar**: critérios abaixo.
6. **Aprender**: post-mortem sem culpa em até 5 dias úteis; ação corretiva vira PR com dono e prazo.

## Comunicação externa

| Destino | Quando | Quem |
|---|---|---|
| Banco Central | Incidente relevante ou interrupção de serviço relevante, de forma tempestiva, conforme regulamentação vigente | Diretor responsável pela política de segurança cibernética |
| ANPD e titulares | Incidente com dado pessoal que possa causar risco ou dano relevante: até 3 dias úteis (Res. CD/ANPD nº 15/2024) | DPO |
| Participantes Pix / parceiros | Quando o incidente afeta a integração deles | Diretor + Comercial |

## Registros e guarda

| Registro | Onde | Guarda |
|---|---|---|
| Ticket, linha do tempo, decisões | Ferramenta de incidentes + notebook Datadog | 10 anos (incidentes Pix) |
| Logs da janela do incidente | S3 com Object Lock (WORM) | 10 anos |
| Post-mortem e ações corretivas | Repositório de documentação | 10 anos |
| Atas de tabletop e testes de continuidade | Repositório de documentação | 5 anos ou mais |
| Relatório anual do plano (data-base 31/12) | Diretoria | Conforme regulamentação vigente |

## Revisão

- Playbooks revisados a cada incidente real e no mínimo uma vez por ano.
- Matriz de cenários revisada junto com os testes de continuidade.
- Mudança em playbook passa por PR com revisão de Segurança (CODEOWNERS).
