# ---------- Acesso de avaliadores: só abrir o túnel, nada mais ----------
# Anexada a um permission set do Identity Center (ou a uma role temporária). Não dá shell na
# instância (sem AWS-StartSSMSession), não lê segredo e só alcança esta instância.
data "aws_iam_policy_document" "lab_tunnel" {
  statement {
    sid     = "TunelSoNestaInstancia"
    actions = ["ssm:StartSession"]
    resources = [
      aws_instance.node.arn,
      "arn:aws:ssm:${var.region}::document/AWS-StartPortForwardingSessionToRemoteHost",
    ]
    condition {
      test     = "BoolIfExists"
      variable = "ssm:SessionDocumentAccessCheck"
      values   = ["true"]
    }
  }
  statement {
    sid       = "EncerrarAPropriaSessao"
    actions   = ["ssm:TerminateSession", "ssm:ResumeSession"]
    resources = ["arn:aws:ssm:*:*:session/$${aws:userid}-*"]
  }
}

resource "aws_iam_policy" "lab_tunnel" {
  name        = "paynorte-lab-tunnel"
  description = "Somente tunel SSM de port forwarding ate a instancia do laboratorio"
  policy      = data.aws_iam_policy_document.lab_tunnel.json
}

output "tunnel_policy_arn" {
  description = "Politica minima para quem so precisa abrir o tunel"
  value       = aws_iam_policy.lab_tunnel.arn
}
