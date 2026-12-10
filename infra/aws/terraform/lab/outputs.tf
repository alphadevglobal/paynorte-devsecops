output "instance_id" {
  value = aws_instance.node.id
}

output "instance_private_ip" {
  value = aws_instance.node.private_ip
}

output "alb_dns_name" {
  value = aws_lb.api.dns_name
}

output "waf_log_group" {
  value = module.waf.log_group_name
}

output "tunnels" {
  description = "Acesso sem portas abertas (Session Manager)"
  value = {
    api     = "scripts/lab-tunnel.sh api      -> https://pix-api.lab.paynorte.internal:8443 (mTLS, via ALB + WAF)"
    argocd  = "scripts/lab-tunnel.sh argocd   -> https://localhost:9443"
    swagger = "scripts/lab-tunnel.sh swagger  -> http://localhost:8081/actuator/swagger-ui (credencial do Actuator)"
  }
}
