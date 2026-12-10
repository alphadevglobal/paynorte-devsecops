# ---------- Trust store do mTLS (só a CA PÚBLICA dos clientes) ----------
resource "aws_kms_key" "truststore" {
  description             = "PayNorte lab - bucket do trust store mTLS"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_s3_bucket" "truststore" {
  bucket        = "paynorte-lab-truststore-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "truststore" {
  bucket                  = aws_s3_bucket.truststore.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "truststore" {
  bucket = aws_s3_bucket.truststore.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.truststore.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "truststore" {
  bucket = aws_s3_bucket.truststore.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_policy" "truststore" {
  bucket = aws_s3_bucket.truststore.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.truststore.arn, "${aws_s3_bucket.truststore.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_s3_object" "client_ca" {
  bucket       = aws_s3_bucket.truststore.id
  key          = "client-ca.pem"
  source       = var.client_ca_pem_path
  etag         = filemd5(var.client_ca_pem_path)
  content_type = "application/x-pem-file"
}

resource "aws_lb_trust_store" "clients" {
  name                                     = "paynorte-lab-clients"
  ca_certificates_bundle_s3_bucket         = aws_s3_bucket.truststore.id
  ca_certificates_bundle_s3_key            = aws_s3_object.client_ca.key
  ca_certificates_bundle_s3_object_version = aws_s3_object.client_ca.version_id
}

# ---------- ALB interno ----------
resource "aws_lb" "api" {
  name                       = "paynorte-lab-pix"
  internal                   = true
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = aws_subnet.lab[*].id
  drop_invalid_header_fields = true
  enable_deletion_protection = false # laboratório: destruído após a demo
}

resource "aws_lb_target_group" "api" {
  name        = "paynorte-lab-pix-api"
  port        = 30443
  protocol    = "HTTPS"
  target_type = "instance"
  vpc_id      = aws_vpc.lab.id
  health_check {
    protocol = "HTTP"
    port     = "30081" # porta de gestão (não roteada pelo listener)
    path     = "/actuator/health/readiness"
    matcher  = "200"
  }
}

resource "aws_lb_target_group_attachment" "api" {
  target_group_arn = aws_lb_target_group.api.arn
  target_id        = aws_instance.node.id
  port             = 30443
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.api.arn
  port              = 443
  protocol          = "HTTPS"
  # TLS 1.3 + 1.2 com ECDHE-RSA-AES128-GCM-SHA256 (Manual de Segurança do SFN, vol. II, seção 2)
  ssl_policy      = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn = var.alb_certificate_arn

  mutual_authentication {
    mode                             = "verify" # sem certificado da CA PayNorte não há handshake
    trust_store_arn                  = aws_lb_trust_store.clients.arn
    ignore_client_certificate_expiry = false
  }

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "application/json"
      status_code  = "404"
      message_body = "{\"status\":404}"
    }
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
  condition {
    path_pattern {
      values = ["/api/v1/pix/keys/*", "/api/v1/pix/payments"]
    }
  }
}

# ---------- WAF (mesmo módulo da produção) ----------
module "waf" {
  source                = "../modules/waf"
  name                  = "paynorte-lab-pix-api"
  region                = var.region
  alb_arn               = aws_lb.api.arn
  associate_alb         = true
  http_client_ua_action = var.http_client_ua_action
  enable_bot_control    = false # ~US$ 10/mês: ligado só em produção
}
