# ---------- IAM da instância: SSM (acesso) + leitura só dos segredos do laboratório ----------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "paynorte-lab-node"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "secrets" {
  name = "read-lab-secrets"
  role = aws_iam_role.node.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "ReadLabSecretsOnly"
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue"]
      Resource = [
        "arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:${var.secrets_prefix}/*",
        "arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:paynorte/datadog/api-key-*",
      ]
    }]
  })
}

resource "aws_iam_instance_profile" "node" {
  name = "paynorte-lab-node"
  role = aws_iam_role.node.name
}

# ---------- Security Groups ----------
resource "aws_security_group" "alb" {
  name        = "paynorte-lab-alb"
  description = "ALB interno da API Pix: entrada so de dentro da VPC (tunel SSM pela instancia)"
  vpc_id      = aws_vpc.lab.id
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS (mTLS) a partir da VPC"
  cidr_ipv4         = var.vpc_cidr
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_node" {
  for_each                     = toset(["30443", "30081"])
  security_group_id            = aws_security_group.alb.id
  description                  = "ALB para NodePort ${each.key}"
  referenced_security_group_id = aws_security_group.node.id
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "node" {
  name        = "paynorte-lab-node"
  description = "No k3s: nenhuma entrada da internet; so o ALB nos NodePorts da API e do health"
  vpc_id      = aws_vpc.lab.id
}

resource "aws_vpc_security_group_ingress_rule" "node_from_alb" {
  for_each                     = toset(["30443", "30081"])
  security_group_id            = aws_security_group.node.id
  description                  = "ALB para NodePort ${each.key}"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
  ip_protocol                  = "tcp"
}

# Saída HTTPS para instalar k3s/ArgoCD, puxar a imagem do GHCR e falar com SSM e Secrets
# Manager. Só a porta 443 e sem nenhuma entrada; em produção vai por NAT + VPC endpoints.
#trivy:ignore:AWS-0104
resource "aws_vpc_security_group_egress_rule" "node_https" {
  security_group_id = aws_security_group.node.id
  description       = "Saida HTTPS (GitHub, GHCR, SSM, Secrets Manager)"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "node_alb" {
  security_group_id            = aws_security_group.node.id
  description                  = "Tunel SSM ate o ALB interno"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "node_dns" {
  security_group_id = aws_security_group.node.id
  description       = "DNS da VPC"
  cidr_ipv4         = "${cidrhost(var.vpc_cidr, 2)}/32"
  from_port         = 53
  to_port           = 53
  ip_protocol       = "udp"
}

# ---------- Instância ----------
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "node" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.lab[0].id
  vpc_security_group_ids      = [aws_security_group.node.id]
  iam_instance_profile        = aws_iam_instance_profile.node.name
  associate_public_ip_address = true # só saída; nenhuma regra de entrada da internet
  monitoring                  = true
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/bootstrap.sh.tftpl", {
    region           = var.region
    k3s_version      = var.k3s_version
    argocd_version   = var.argocd_version
    git_repo_url     = var.git_repo_url
    secrets_prefix   = var.secrets_prefix
    dd_site          = var.dd_site
    dd_chart_version = var.dd_chart_version
  })

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 1          # pods não alcançam as credenciais da instância
  }

  root_block_device {
    volume_size           = 30
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = { Name = "paynorte-lab-k3s" }
}
