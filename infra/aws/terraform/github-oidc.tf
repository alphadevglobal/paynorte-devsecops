# Problema 1 + 2 do case: pipeline sem chave de acesso de longa duração.
# O GitHub Actions apresenta um token OIDC assinado; a AWS só emite credencial
# temporária (1h) se o token vier DESTE repositório e DA branch main.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# Formato do "sub": o GitHub pode emitir o sub IMUTÁVEL, com os IDs numéricos do dono e do
# repositório (repo:dono@ID/repo@ID:...). Ele impede "repo-jacking": se o repositório for
# apagado e recriado com o mesmo nome por outra pessoa, o ID muda e a role recusa o token.
# Consulte: gh api repos/<dono>/<repo>/actions/oidc/customization/sub
locals {
  github_sub_prefix = var.github_owner_id != "" && var.github_repo_id != "" ? (
    "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}"
  ) : "repo:${var.github_owner}/${var.github_repo}"
}

data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.github_sub_prefix}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_ecr_push" {
  name                 = "gha-${var.github_repo}-ecr-push"
  description          = "GitHub Actions (main) publica imagens no ECR da pix-api. Sem chaves de acesso."
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "ecr_push" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"] # a API não suporta restrição por recurso
  }
  statement {
    sid = "PushOnlyPixApi"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload",
      "ecr:DescribeImages", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
    ]
    resources = [aws_ecr_repository.pix_api.arn]
  }
  statement {
    sid       = "UseRepoKmsKey"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [aws_kms_key.ecr.arn]
  }
}

resource "aws_iam_role_policy" "github_ecr_push" {
  name   = "ecr-push-pix-api"
  role   = aws_iam_role.github_ecr_push.id
  policy = data.aws_iam_policy_document.ecr_push.json
}
