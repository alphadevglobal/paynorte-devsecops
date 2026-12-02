# Registry privado: tags imutáveis (o que foi escaneado é o que roda),
# scan na entrada e criptografia com chave KMS própria.
resource "aws_kms_key" "ecr" {
  description             = "Criptografia das imagens da PayNorte no ECR"
  enable_key_rotation     = true
  deletion_window_in_days = 30
}

resource "aws_kms_alias" "ecr" {
  name          = "alias/paynorte-ecr"
  target_key_id = aws_kms_key.ecr.key_id
}

resource "aws_ecr_repository" "pix_api" {
  name                 = "paynorte/pix-api"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.ecr.arn
  }
}

resource "aws_ecr_lifecycle_policy" "pix_api" {
  repository = aws_ecr_repository.pix_api.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Mantém as 50 imagens mais recentes"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 50 }
      action       = { type = "expire" }
    }]
  })
}

# Baseline de conta (custo zero): controles do Security Hub em nível de conta.
module "account_baseline" {
  source = "./modules/account-baseline"
}
