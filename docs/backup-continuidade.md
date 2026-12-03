# Backup e continuidade: RTO e RPO

**RTO** (Recovery Time Objective): quanto tempo o serviço pode ficar fora até voltar.
**RPO** (Recovery Point Objective): quanto dado se aceita perder, medido em tempo.

As metas abaixo são a proposta para produção; Negócio e Compliance aprovam na semana 2 junto com
a análise de impacto (BIA). Os cenários de indisponibilidade entram nos testes de continuidade
(matriz de cenários, [C6](resposta-incidentes/pb-06-indisponibilidade-pix.md)).

## Metas por componente (produção)

| Componente | Como protege | RTO | RPO |
|---|---|---|---|
| API Pix (stateless, EKS multi-AZ) | Réplicas em 3 AZs, PDB, GitOps reconstrói a partir do Git e da imagem assinada | 15 min | não se aplica (sem estado) |
| Banco transacional (Aurora/RDS) | Multi-AZ síncrono + PITR + snapshot diário no AWS Backup | 30 min | ≤ 5 min (PITR); 0 em falha de AZ |
| CA e trust store do mTLS | S3 versionado + AWS Backup diário | 1 h | 24 h (mudança rara e versionada) |
| Segredos | Secrets Manager com réplica em outra região | 1 h | 0 |
| Logs de auditoria e CloudTrail | S3 com Object Lock (WORM), réplica entre contas | não se aplica | 0 |
| Infraestrutura | Terraform no Git, state em S3 versionado | 2 h (região nova) | 0 |

## Política de backup (produção)

- **AWS Backup com política da organização** (Organizations backup policy): toda conta de workload
  herda o plano; recurso com a tag `backup=pix-critico` entra sozinho.
- **Retenção:** diário por 35 dias, mensal por 12 meses; logs e evidências de incidente por 10 anos
  em WORM (Manual de Segurança do Pix, 7.4).
- **Cofre imutável:** Vault Lock em modo compliance; nem o administrador da conta apaga antes do prazo
  (proteção contra ransomware e credencial comprometida).
- **Cópia fora do raio de explosão:** cópia para uma conta de backup dedicada e para outra região.
- **Teste de restauração trimestral** com tempo medido contra o RTO; o relatório do AWS Backup Audit
  Manager é a evidência para a auditoria.

## No laboratório (aplicado, `infra/aws/terraform/lab/backup.tf`)

| Item | Configuração |
|---|---|
| Cofre | `paynorte-lab`, criptografado com KMS próprio (rotação ligada) |
| Plano | `paynorte-lab-diario`: todo dia às 02:00 (Brasília), retenção de 7 dias |
| Recursos | nó do cluster (EBS) e bucket do trust store do mTLS |
| Papel | `paynorte-lab-backup`, só com as políticas gerenciadas do AWS Backup |
| RPO / RTO do laboratório | 24 h / reconstrução por `terraform apply` + ArgoCD (cluster sem estado) |

Diferenças assumidas no laboratório: sem Vault Lock (o laboratório é destruído após a demo), sem
cópia entre regiões e retenção curta para manter o custo baixo.
