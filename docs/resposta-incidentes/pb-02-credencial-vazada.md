# PB-02 · Credencial ou segredo vazado

**Cenário C2.** Chave de acesso AWS, token, senha, chave de API ou certificado de cliente exposto
(repositório, log, chat, ferramenta de terceiros) ou usado de forma anômala.

**Gatilhos:** gitleaks no pipeline ou no histórico; GuardDuty (`UnauthorizedAccess:IAMUser/*`,
`InstanceCredentialExfiltration`); alarme de criação de access key ou de uso da raiz; aviso do
GitHub Secret Scanning ou de terceiro.

**Severidade inicial:** SEV1 se for credencial de produção; SEV2 nos demais casos.

| Tempo | Ação |
|---|---|
| 0–15 min | **Revogar primeiro, investigar depois.** Chave AWS: `aws iam update-access-key --status Inactive`. Token/chave de API: revogar no provedor. Certificado de cliente mTLS: revogar na CA e remover do trust store; como o token OAuth2 é vinculado ao certificado (RFC 8705), o token roubado para de funcionar junto |
| 15–60 min | **Medir o uso.** CloudTrail por `accessKeyId` desde a data da exposição: quais APIs, de quais IPs, o que foi criado. No Datadog, filtrar `client_id` e o thumbprint do certificado |
| 1–4 h | **Desfazer o que o atacante fez.** Remover usuários, chaves, roles e recursos criados; verificar persistência (Lambda, regras do EventBridge, políticas de recurso) |
| 1–24 h | **Rotacionar o que dependia do segredo** e mover para o Secrets Manager/OIDC. O segredo sai do histórico do Git, mas é tratado como público para sempre |
| D+5 | Post-mortem: por que o segredo existia como texto? Ação típica: OIDC no pipeline, Pod Identity, pre-commit com gitleaks |

**Evidências a guardar:** achado original, horário da revogação, consulta do CloudTrail, lista do que
foi desfeito, PR de rotação.

**Encerramento:** segredo revogado e substituído, nenhum uso após a revogação por 72 h, ação
corretiva com dono.
