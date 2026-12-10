# PB-05 · Vazamento de dado pessoal

**Cenário C5.** Dado pessoal de cliente (CPF, nome, dados de conta) acessado ou divulgado sem
autorização: enumeração bem-sucedida em escala, exportação indevida, bucket exposto, terceiro
comprometido.

**Gatilhos:** monitor de enumeração com alto volume de FOUND por um cliente; Macie/Config apontando
bucket público; aviso de terceiro, de pesquisador ou de imprensa; dado encontrado à venda.

**Severidade inicial:** SEV1.

| Tempo | Ação |
|---|---|
| 0–1 h | **Conter.** Seguir o playbook da origem (PB-01 enumeração, PB-02 credencial, PB-04 runtime); bloquear o canal de saída |
| 1–24 h | **Dimensionar.** Quais titulares e quais campos. A API devolve dados mascarados e o log de auditoria guarda só o hash da chave consultada: cruzar hashes com a base para listar titulares afetados sem espalhar o dado |
| 24–48 h | **Avaliar risco ao titular** com o DPO: dado mascarado tem risco menor que dado completo |
| até 3 dias úteis | **Comunicar a ANPD e os titulares** quando houver risco ou dano relevante (Res. CD/ANPD nº 15/2024); avaliar comunicação ao Banco Central como incidente relevante |
| D+5 | Post-mortem; revisar minimização e mascaramento |

**Evidências a guardar:** linha do tempo, consulta que definiu os titulares afetados, parecer do DPO,
protocolo da comunicação à ANPD, comunicações aos titulares.

**Encerramento:** canal fechado, comunicações feitas, ações corretivas com dono.
