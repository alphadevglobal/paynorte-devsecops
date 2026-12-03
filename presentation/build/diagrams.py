"""Gera os diagramas de arquitetura (SVG) em docs/. Rodar: python3 diagrams.py"""
from pathlib import Path
from xml.sax.saxutils import escape

INK, TEAL, DEEP, MINT, MIST = "#14152B", "#4C5BD4", "#23264F", "#7C8CF8", "#EEF0F8"
CORAL, AMBER, SLATE, GRAY, WHITE = "#E5484D", "#F2A93B", "#8E6CC9", "#5E6378", "#FFFFFF"
FONT = "Arial, Helvetica, sans-serif"
OUT = Path(__file__).resolve().parents[2] / "docs"


class Svg:
    def __init__(self, w, h):
        self.w, self.h, self.items = w, h, []

    def rect(self, x, y, w, h, fill=WHITE, stroke=None, rx=14, sw=2, dash=None):
        s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
        d = f' stroke-dasharray="{dash}"' if dash else ""
        self.items.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}"{s}{d}/>')

    def text(self, x, y, txt, size=16, color=INK, weight="normal", anchor="start"):
        lines = txt if isinstance(txt, list) else [txt]
        for i, line in enumerate(lines):
            self.items.append(
                f'<text x="{x}" y="{y + i * size * 1.3}" font-family="{FONT}" font-size="{size}" '
                f'font-weight="{weight}" fill="{color}" text-anchor="{anchor}">{escape(line)}</text>')

    def arrow(self, x1, y1, x2, y2, color=TEAL, sw=3, dash=None):
        d = f' stroke-dasharray="{dash}"' if dash else ""
        mid = "arrowC" if color == CORAL else "arrowT"
        self.items.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" '
                          f'stroke-width="{sw}"{d} marker-end="url(#{mid})"/>')

    def card(self, x, y, w, h, title, lines, fill=WHITE, stroke=TEAL, tcolor=DEEP, size=14, tsize=18, pad=16):
        self.rect(x, y, w, h, fill=fill, stroke=stroke)
        self.text(x + pad, y + 30, title, tsize, tcolor, "bold")
        self.text(x + pad, y + 56, lines, size, INK)

    def chip(self, x, y, w, label, status, color):
        self.rect(x, y, w, 46, fill=WHITE, stroke=color, rx=10)
        self.text(x + 12, y + 29, label, 14, INK, "bold")
        self.rect(x + w - 112, y + 11, 100, 24, fill=color, rx=12)
        self.text(x + w - 62, y + 28, status, 12, WHITE, "bold", "middle")

    def save(self, name):
        defs = (f'<defs>'
                f'<marker id="arrowT" markerWidth="10" markerHeight="10" refX="8" refY="5" orient="auto">'
                f'<path d="M0,0 L10,5 L0,10 z" fill="{TEAL}"/></marker>'
                f'<marker id="arrowC" markerWidth="10" markerHeight="10" refX="8" refY="5" orient="auto">'
                f'<path d="M0,0 L10,5 L0,10 z" fill="{CORAL}"/></marker></defs>')
        body = "\n".join(self.items)
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" '
               f'viewBox="0 0 {self.w} {self.h}">{defs}<rect width="100%" height="100%" fill="{WHITE}"/>{body}</svg>')
        (OUT / name).write_text(svg, encoding="utf-8")
        print("ok", OUT / name)


def pipeline():
    s = Svg(1600, 720)
    s.text(40, 56, "Pipeline DevSecOps — do commit à produção", 30, INK, "bold")
    s.text(40, 88, "Cada problema do case virou um gate automático ou uma política. O crítico bloqueia; o resto é medido.", 17, GRAY)

    s.card(40, 140, 190, 150, "Dev", ["IDE", "pre-commit:", "gitleaks"])
    s.arrow(232, 215, 262, 215)
    s.card(266, 140, 210, 150, "Pull Request", ["CODEOWNERS", "revisão obrigatória", "checks exigidos"])
    s.arrow(478, 215, 508, 215)

    # CI gates
    s.rect(512, 120, 560, 420, fill=MIST, stroke=TEAL)
    s.text(532, 156, "CI · GitHub Actions / Bitbucket Pipelines", 18, DEEP, "bold")
    chips = [
        ("1  Segredos · gitleaks", "BLOQUEIA", CORAL),
        ("2  Build + testes (auth, mTLS)", "BLOQUEIA", CORAL),
        ("3  SAST · Semgrep", "RELATÓRIO", AMBER),
        ("4  SCA · Trivy (CVE crítica)", "BLOQUEIA", CORAL),
        ("5  IaC · Trivy config + Kyverno", "BLOQUEIA", CORAL),
        ("6  Imagem: não-root, SBOM, cosign", "BLOQUEIA", CORAL),
        ("7  DAST · OWASP ZAP com mTLS", "BLOQUEIA", CORAL),
        ("8  Qualidade · SonarQube Cloud", "BLOQUEIA", CORAL),
    ]
    for i, (label, st, c) in enumerate(chips):
        s.chip(532, 170 + i * 45, 520, label, st, c)

    s.arrow(1074, 215, 1104, 215)
    s.card(1108, 140, 210, 150, "Amazon ECR", ["tag imutável", "scan on push · KMS", "push via OIDC", "(sem chave)"])
    s.arrow(1320, 215, 1350, 215)
    s.card(1354, 140, 206, 150, "GitOps", ["PR de versão no", "repo de manifests"])
    s.arrow(1457, 292, 1457, 332)
    s.card(1354, 336, 206, 120, "ArgoCD", ["sync + selfHeal", "(desfaz drift)"])
    s.arrow(1457, 458, 1457, 498)
    s.card(1286, 502, 274, 150, "EKS · admissão", ["PSA restricted", "Kyverno: registry,", "assinatura, limits, probes"])

    # Fail path
    s.arrow(792, 542, 792, 568, CORAL)
    s.rect(512, 570, 560, 82, fill="#FCE8E9", stroke=CORAL)
    s.text(532, 602, "PR bloqueado — ex.: log4j-core 2.14.1 → CVE-2021-44228 (CRÍTICA)", 16, CORAL, "bold")
    s.text(532, 630, "a imagem nem é construída; nada vulnerável chega ao registry", 15, INK)

    s.rect(40, 330, 436, 322, fill=WHITE, stroke=GRAY, dash="6 6")
    s.text(60, 366, "Evidências geradas sem esforço manual", 18, DEEP, "bold")
    s.text(60, 398, ["• relatórios de scan por execução",
                     "• SBOM CycloneDX (app e imagem)",
                     "• assinatura e atestado da imagem",
                     "• aprovações do PR (quem/quando)",
                     "• histórico de sync do ArgoCD",
                     "• trilha CloudTrail do deploy"], 16, INK)
    s.save("arquitetura-pipeline.svg")


def aws():
    s = Svg(1600, 1000)
    s.text(40, 56, "Ambiente AWS proposto — PayNorte", 30, INK, "bold")
    s.text(40, 88, "Menor privilégio, contas por ambiente, credenciais temporárias e API Pix protegida em camadas.", 17, GRAY)

    # Entrada
    s.card(40, 130, 250, 110, "Clientes", ["PSPs, empresas,", "app PayNorte"], stroke=SLATE, tcolor=SLATE)
    s.arrow(165, 242, 165, 272)
    s.card(40, 276, 250, 96, "Route 53 + Shield", ["DDoS camada 3/4"], stroke=SLATE, tcolor=SLATE)
    s.arrow(165, 374, 165, 404)
    s.rect(40, 408, 250, 236, fill="#FCE8E9", stroke=CORAL)
    s.text(56, 440, "AWS WAF", 20, CORAL, "bold")
    s.text(56, 470, ["Reputação de IP, OWASP", "Regras próprias: UA de", "ataque, caminho, tamanho",
                     "Alavanca: bloquear curl", "Rate: IP, credencial, país", "Logs 2 anos → Datadog"], 15, INK)
    s.arrow(165, 646, 165, 676)
    s.card(40, 680, 250, 96, "ALB", ["TLS 1.3 · mTLS (verify)", "Actuator não exposto"], stroke=SLATE, tcolor=SLATE)
    s.arrow(292, 728, 352, 728)

    # VPC prod
    s.rect(356, 130, 700, 690, fill=MIST, stroke=TEAL, dash="8 6")
    s.text(376, 164, "Conta prod · VPC sa-east-1 · subnets privadas", 18, DEEP, "bold")
    s.rect(380, 186, 652, 380, fill=WHITE, stroke=TEAL)
    s.text(400, 218, "Amazon EKS", 20, DEEP, "bold")
    s.rect(400, 236, 300, 170, fill=MIST, stroke=MINT, rx=10)
    s.text(416, 264, "namespace pix", 16, DEEP, "bold")
    s.text(416, 290, ["pix-api · UID 65532 · rootfs RO", "token vinculado ao certificado",
                      "(RFC 8705) · JVM 70% do limit", "NetworkPolicy default-deny"], 14, INK)
    s.rect(720, 236, 292, 80, fill=MIST, stroke=MINT, rx=10)
    s.text(736, 264, "External Secrets", 16, DEEP, "bold")
    s.text(736, 290, "Pod Identity → Secrets Manager", 14, INK)
    s.rect(720, 326, 292, 80, fill=MIST, stroke=MINT, rx=10)
    s.text(736, 354, "ArgoCD + Kyverno", 16, DEEP, "bold")
    s.text(736, 380, "GitOps e admissão", 14, INK)
    s.rect(400, 424, 612, 124, fill=WHITE, stroke=MINT, rx=10)
    s.text(416, 452, "Sem acesso humano de escrita", 16, DEEP, "bold")
    s.text(416, 478, ["kubectl só leitura (ProdOperator 1h); mudança = PR → pipeline → ArgoCD",
                      "Break-glass: admin 1h com aprovação, alerta em tempo real"], 14, INK)

    for i, (t, l) in enumerate([("RDS PostgreSQL", ["KMS · Multi-AZ", "IAM auth"]),
                                ("MongoDB", ["PrivateLink", "TLS + KMS"]),
                                ("SQS / SNS", ["VPC endpoints", "KMS"]),
                                ("Secrets Manager", ["rotação", "automática"])]):
        x = 380 + i * 166
        s.card(x, 590, 154, 130, t, l, stroke=TEAL, size=14, tsize=15, pad=12)
    s.text(380, 760, ["Egress controlado: apenas endpoints privados (VPC endpoints / PrivateLink).",
                      "Nenhum banco exposto à internet."], 14, GRAY)

    # Organização
    s.rect(1090, 130, 470, 690, fill=WHITE, stroke=SLATE)
    s.text(1110, 164, "AWS Organizations", 20, SLATE, "bold")
    s.card(1110, 184, 430, 120, "Management", ["IAM Identity Center + IdP (MFA)", "SCPs: sem root, sem chave longa, só BR"],
           stroke=SLATE, tcolor=SLATE)
    s.card(1110, 318, 430, 120, "Security (admin delegado)", ["GuardDuty · Security Hub (FSBP+CIS)", "Access Analyzer · Inspector"],
           stroke=SLATE, tcolor=SLATE)
    s.card(1110, 452, 430, 120, "Log Archive", ["CloudTrail da organização, Config, WAF", "S3 Object Lock (WORM) + KMS"],
           stroke=SLATE, tcolor=SLATE)
    s.rect(1110, 586, 430, 214, fill=MIST, stroke=TEAL)
    s.text(1130, 618, "OU Workloads", 18, DEEP, "bold")
    for i, (acc, desc) in enumerate([("dev", "Developer 8h"), ("hml", "ReadOnly/Dev"), ("prod", "ReadOnly · Operator 1h")]):
        x = 1130 + i * 136
        s.rect(x, 636, 124, 140, fill=WHITE, stroke=TEAL, rx=10)
        s.text(x + 62, 676, acc, 20, DEEP, "bold", "middle")
        s.text(x + 62, 706, desc.split(" · ") if " · " in desc else [desc], 13, INK, anchor="middle")

    # Pessoas e CI
    s.rect(40, 850, 1016, 120, fill=WHITE, stroke=GRAY, dash="6 6")
    s.text(60, 884, "Acesso sem credencial de longa duração", 18, DEEP, "bold")
    s.text(60, 914, ["Pessoas → IdP corporativo → Identity Center (MFA) → permission set temporário (1–8h)",
                     "Pipeline → token OIDC → role com push só no ECR da pix-api (branch main)  ·  Pods → EKS Pod Identity"], 15, INK)
    s.rect(1090, 850, 470, 120, fill="#FCE8E9", stroke=CORAL)
    s.text(1110, 884, "Detecção e resposta", 18, CORAL, "bold")
    s.text(1110, 914, ["Alarmes CIS + WAF + GuardDuty + Datadog", "→ plantão / SOC 24x7 → runbook + notebook"], 15, INK)
    s.save("arquitetura-aws.svg")


if __name__ == "__main__":
    pipeline()
    aws()
