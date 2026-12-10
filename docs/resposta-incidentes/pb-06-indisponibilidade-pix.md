# PB-06 · Indisponibilidade da API Pix

**Cenário C6.** A API Pix para de responder ou degrada: DDoS, falha de dependência (banco, DICT,
rede), deploy com defeito, OOMKilled em cascata.

**Gatilhos:** monitor "[Pix] API sem alvo saudável no ALB"; aumento de 5xx no ALB; Shield Advanced;
alerta de latência; aviso de participante.

**Severidade inicial:** SEV1 (Pix é 24x7).

| Tempo | Ação |
|---|---|
| 0–15 min | **Saber se é ataque ou falha.** Volume no WAF e no Shield (ataque) versus erros da aplicação e eventos do cluster (falha). Último deploy? Se sim, rollback pelo ArgoCD/Argo Rollouts |
| 15–30 min | **Ataque:** rate limits mais baixos, IP set de emergência, Bot Control em BLOCK, acionar o AWS Shield Response Team. **Falha:** escalar réplicas, isolar a dependência com defeito, rollback |
| 30–60 min | **Comunicar** participantes afetados; avaliar comunicação ao Banco Central como interrupção de serviço relevante |
| até restaurar | Acompanhar SLO; registrar a janela exata de indisponibilidade em UTC |
| D+5 | Post-mortem; ajuste de limites, HPA, PDB, testes de carga |

**Evidências a guardar:** janela de indisponibilidade, métricas do ALB e do WAF, decisão de rollback,
comunicações.

**Encerramento:** SLO restabelecido por 24 h, causa raiz identificada.

**Exercício:** entra no teste de continuidade de negócios semestral (falha de AZ, rollback de
deploy, perda de dependência).
