# Rota PÚBLICA de demonstração da API Pix, para testar o WAF da internet (ex.: GoTestWAF).
# Desligada por padrão (public_demo_enabled = false). No Pix real a API não fica na internet
# (Manual de Segurança do SFN, vol. II, seção 2): esta rota existe só no laboratório.
#
# Diferenças em relação ao ALB interno:
#   - sem mTLS no listener: qualquer cliente faz o handshake e chega ao WAF;
#   - Web ACL própria, do MESMO módulo e com as MESMAS regras, mais o bloqueio de cabeçalhos
#     X-Amzn-Mtls-* enviados pelo cliente. Testado: o ALB já descarta esses cabeçalhos (um
#     certificado real forjado no cabeçalho + token válido recebe 401); a regra é a 2ª camada;
#   - a API continua exigindo token OAuth2: sem token válido a resposta é 401.
variable "public_demo_enabled" {
  description = "Cria o ALB público de demonstração com WAF próprio"
  type        = bool
  default     = false
}

locals {
  public = var.public_demo_enabled ? 1 : 0
}

resource "aws_security_group" "alb_public" {
  count       = local.public
  name        = "paynorte-lab-alb-publico"
  description = "ALB publico de demonstracao: HTTPS da internet, protegido pelo WAF"
  vpc_id      = aws_vpc.lab.id
}

# Entrada da internet é o objetivo desta rota; o filtro é o WAF.
#trivy:ignore:AWS-0107
resource "aws_vpc_security_group_ingress_rule" "alb_public_https" {
  count             = local.public
  security_group_id = aws_security_group.alb_public[0].id
  description       = "HTTPS da internet (filtrado pelo WAF)"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_public_to_node" {
  for_each                     = var.public_demo_enabled ? toset(["30443", "30081"]) : toset([])
  security_group_id            = aws_security_group.alb_public[0].id
  description                  = "ALB publico para NodePort ${each.key}"
  referenced_security_group_id = aws_security_group.node.id
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "node_from_alb_public" {
  for_each                     = var.public_demo_enabled ? toset(["30443", "30081"]) : toset([])
  security_group_id            = aws_security_group.node.id
  description                  = "ALB publico para NodePort ${each.key}"
  referenced_security_group_id = aws_security_group.alb_public[0].id
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
  ip_protocol                  = "tcp"
}

#trivy:ignore:AWS-0053
resource "aws_lb" "public" {
  count                      = local.public
  name                       = "paynorte-lab-pix-publico"
  internal                   = false # público de propósito (ver cabeçalho do arquivo)
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb_public[0].id]
  subnets                    = aws_subnet.lab[*].id
  drop_invalid_header_fields = true
  enable_deletion_protection = false
}

# Um target group só pode estar em um ALB: o público tem o seu, apontando para o mesmo nó.
resource "aws_lb_target_group" "public" {
  count       = local.public
  name        = "paynorte-lab-pix-publico"
  port        = 30443
  protocol    = "HTTPS"
  target_type = "instance"
  vpc_id      = aws_vpc.lab.id
  health_check {
    protocol = "HTTP"
    port     = "30081"
    path     = "/actuator/health/readiness"
    matcher  = "200"
  }
}

resource "aws_lb_target_group_attachment" "public" {
  count            = local.public
  target_group_arn = aws_lb_target_group.public[0].arn
  target_id        = aws_instance.node.id
  port             = 30443
}

resource "aws_lb_listener" "public_https" {
  count             = local.public
  load_balancer_arn = aws_lb.public[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.alb_certificate_arn

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "application/json"
      status_code  = "404"
      message_body = "{\"status\":404}"
    }
  }
}

resource "aws_lb_listener_rule" "public_api" {
  count        = local.public
  listener_arn = aws_lb_listener.public_https[0].arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.public[0].arn
  }
  condition {
    path_pattern {
      values = ["/api/v1/pix/keys/*"]
    }
  }
}

module "waf_public" {
  count                      = local.public
  source                     = "../modules/waf"
  name                       = "paynorte-lab-pix-api-publica"
  region                     = var.region
  alb_arn                    = aws_lb.public[0].arn
  associate_alb              = true
  http_client_ua_action      = var.http_client_ua_action
  enable_bot_control         = false
  block_mtls_header_spoofing = true
}

output "public_url" {
  value = var.public_demo_enabled ? "https://${aws_lb.public[0].dns_name}/api/v1/pix/keys/12345678909" : "rota pública desligada (public_demo_enabled = false)"
}

output "public_waf_log_group" {
  value = var.public_demo_enabled ? module.waf_public[0].log_group_name : ""
}
