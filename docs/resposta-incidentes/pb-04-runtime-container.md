# PB-04 · Comportamento suspeito em container

**Cenário C4.** Algo roda dentro de um pod que não deveria: shell interativo, leitura de arquivo
sensível, binário escrito em tempo de execução, conexão de saída inesperada, escalada de
privilégio.

**Gatilhos:** alerta do **Falco** no cluster (enviado ao Datadog, monitor "[Runtime] Falco: evento
crítico em container"); GuardDuty Runtime Monitoring (EKS); admissão do Kyverno recusando pod
inesperado.

**Por que o risco já é menor aqui:** a pix-api roda distroless (sem shell), com UID 65532, rootfs
somente leitura, sem capabilities e com NetworkPolicy default-deny. Um shell num pod de aplicação é,
por si só, sinal forte de comprometimento.

**Severidade inicial:** SEV1 em namespace de produção com dado de cliente; SEV2 nos demais.

| Tempo | Ação |
|---|---|
| 0–15 min | **Isolar sem destruir a evidência.** Aplicar NetworkPolicy de quarentena no pod (`kubectl label pod <pod> quarentena=true`, a política nega toda entrada e saída). Não apagar o pod ainda |
| 15–60 min | **Coletar.** `kubectl debug` com container efêmero para inspecionar processos e arquivos; exportar os eventos do Falco e os logs do pod; registrar o digest da imagem |
| 1–4 h | **Entender a entrada.** A imagem é a assinada pelo pipeline (cosign)? Houve exploração de vulnerabilidade (ver PB-03) ou credencial (ver PB-02)? |
| 4–24 h | **Erradicar.** Reimplantar a partir do digest assinado (o ArgoCD restaura o estado do Git); rotacionar segredos que o pod lia; corrigir a causa |
| D+5 | Post-mortem; nova regra do Falco ou política do Kyverno se faltou detecção ou bloqueio |

**Evidências a guardar:** eventos do Falco, saída do `kubectl debug`, digest e assinatura da imagem,
histórico de sync do ArgoCD.

**Encerramento:** pod substituído por imagem assinada, segredos rotacionados, causa corrigida.

**Exercício mensal:** gerar evento sintético (`kubectl exec` em pod de teste executando `cat
/etc/shadow`) e confirmar que o alerta chega ao Datadog em menos de 2 minutos.
