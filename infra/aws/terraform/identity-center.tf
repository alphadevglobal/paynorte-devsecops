# Problema 1: devs com usuário IAM admin e chave sem rotação em produção.
#
# Modelo novo (IAM Identity Center / SSO, credenciais sempre temporárias):
#
#   Grupo (IdP)          Conta dev          Conta hml          Conta prod
#   -------------------  -----------------  -----------------  ------------------------------
#   pix-developers       Developer (8h)     ReadOnly (8h)      ReadOnly (4h)
#   pix-sre              Developer (8h)     Developer (8h)     ProdOperator (1h)
#   security             SecurityAudit      SecurityAudit      SecurityAudit
#   (sob aprovação)      -                  -                  BreakGlassAdmin (1h, JIT)
#
# Ninguém tem acesso de escrita permanente em produção. Mudança em prod = pipeline/GitOps.
# Acesso emergencial: BreakGlassAdmin atribuído temporariamente via fluxo de aprovação
# (ex.: AWS TEAM - Temporary Elevated Access Management), registrado no CloudTrail.

variable "accounts" {
  description = "IDs das contas por ambiente (AWS Organizations)"
  type        = map(string)
  default     = {} # ex.: { dev = "111111111111", hml = "222222222222", prod = "333333333333" }
}

data "aws_ssoadmin_instances" "this" {
  count = var.enable_identity_center ? 1 : 0
}

locals {
  sso_arn      = var.enable_identity_center ? tolist(data.aws_ssoadmin_instances.this[0].arns)[0] : ""
  identity_sid = var.enable_identity_center ? tolist(data.aws_ssoadmin_instances.this[0].identity_store_ids)[0] : ""

  permission_sets = {
    ReadOnly        = { duration = "PT8H", managed = ["arn:aws:iam::aws:policy/ReadOnlyAccess"], desc = "Leitura geral" }
    Developer       = { duration = "PT8H", managed = ["arn:aws:iam::aws:policy/PowerUserAccess"], desc = "Desenvolvimento (sem IAM) - somente dev/hml" }
    ProdOperator    = { duration = "PT1H", managed = ["arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"], desc = "Operacao de prod: leitura + acoes operacionais restritas" }
    SecurityAudit   = { duration = "PT8H", managed = ["arn:aws:iam::aws:policy/SecurityAudit", "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"], desc = "Auditoria e resposta a incidente" }
    BreakGlassAdmin = { duration = "PT1H", managed = ["arn:aws:iam::aws:policy/AdministratorAccess"], desc = "Emergencia - atribuicao temporaria com aprovacao" }
  }

  # pares grupo -> conta -> permission set (atribuições permanentes)
  assignments = var.enable_identity_center ? {
    for a in flatten([
      for g, envs in {
        "pix-developers" = { dev = "Developer", hml = "ReadOnly", prod = "ReadOnly" }
        "pix-sre"        = { dev = "Developer", hml = "Developer", prod = "ProdOperator" }
        "security"       = { dev = "SecurityAudit", hml = "SecurityAudit", prod = "SecurityAudit" }
        } : [
        for env, ps in envs : { key = "${g}-${env}", group = g, account = var.accounts[env], ps = ps }
        if contains(keys(var.accounts), env)
      ]
    ]) : a.key => a
  } : {}
}

resource "aws_ssoadmin_permission_set" "this" {
  for_each         = var.enable_identity_center ? local.permission_sets : {}
  name             = each.key
  description      = each.value.desc
  instance_arn     = local.sso_arn
  session_duration = each.value.duration
}

resource "aws_ssoadmin_managed_policy_attachment" "this" {
  for_each = var.enable_identity_center ? {
    for pair in flatten([for ps, cfg in local.permission_sets : [for p in cfg.managed : { k = "${ps}|${p}", ps = ps, p = p }]]) : pair.k => pair
  } : {}
  instance_arn       = local.sso_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.ps].arn
  managed_policy_arn = each.value.p
}

# ProdOperator: além de leitura, só ações operacionais específicas e auditáveis.
resource "aws_ssoadmin_permission_set_inline_policy" "prod_operator" {
  count              = var.enable_identity_center ? 1 : 0
  instance_arn       = local.sso_arn
  permission_set_arn = aws_ssoadmin_permission_set.this["ProdOperator"].arn
  inline_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Só os clusters da PayNorte, só na região de São Paulo
        Sid      = "OperateEks"
        Effect   = "Allow"
        Action   = ["eks:DescribeCluster", "eks:AccessKubernetesApi"]
        Resource = "arn:aws:eks:sa-east-1:*:cluster/paynorte-*"
      },
      {
        Sid      = "ReadPayNorteLogs"
        Effect   = "Allow"
        Action   = ["logs:StartQuery", "logs:FilterLogEvents"]
        Resource = "arn:aws:logs:sa-east-1:*:log-group:/paynorte/*"
      },
      {
        # Estas ações não suportam restrição por recurso (limitação da AWS); somente leitura
        Sid      = "ReadOnlyWithoutResourceLevel"
        Effect   = "Allow"
        Action   = ["eks:ListClusters", "logs:GetQueryResults", "cloudwatch:GetMetricData"]
        Resource = "*"
      },
      {
        Sid      = "NeverReadSecrets"
        Effect   = "Deny"
        Action   = ["secretsmanager:GetSecretValue", "kms:Decrypt"]
        Resource = "*"
      }
    ]
  })
}

resource "aws_identitystore_group" "this" {
  for_each          = var.enable_identity_center ? toset(["pix-developers", "pix-sre", "security", "break-glass-approvers"]) : toset([])
  identity_store_id = local.identity_sid
  display_name      = each.key
  description       = "Gerenciado por Terraform - PayNorte"
}

resource "aws_ssoadmin_account_assignment" "this" {
  for_each           = local.assignments
  instance_arn       = local.sso_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.ps].arn
  principal_id       = aws_identitystore_group.this[each.value.group].group_id
  principal_type     = "GROUP"
  target_id          = each.value.account
  target_type        = "AWS_ACCOUNT"
}
