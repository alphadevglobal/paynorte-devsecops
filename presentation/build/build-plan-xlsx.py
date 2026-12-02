"""Gera presentation/PayNorte-Plano-90-dias.xlsx a partir de plano.json."""
import datetime as dt
import json
from pathlib import Path

from openpyxl import Workbook
from openpyxl.comments import Comment
from openpyxl.formatting.rule import CellIsRule, FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "PayNorte-Plano-90-dias.xlsx"
d = json.loads((HERE / "plano.json").read_text(encoding="utf-8"))

INK, DEEP, TEAL, MINT, MIST = "0F1F22", "0F4C4A", "0E7C72", "2BB5A3", "EAF3F1"
CORAL, AMBER, SLATE, GRAY = "E4572E", "F2A541", "3D5A80", "5F6F73"
INPUT = "FFF2CC"  # amarelo claro: células editáveis
F = "Arial"


def cf_fill(color):
    """Preenchimento para formatação condicional: o Excel usa bgColor em DXF sólido."""
    return PatternFill(fill_type="solid", fgColor=color, bgColor=color)

thin = Side(style="thin", color="D5E3E0")
BORDER = Border(left=thin, right=thin, top=thin, bottom=thin)
H_FONT = Font(name=F, bold=True, color="FFFFFF", size=10)
H_FILL = PatternFill("solid", fgColor=DEEP)
B_FONT = Font(name=F, size=10, color=INK)
WRAP = Alignment(wrap_text=True, vertical="top")
CENTER = Alignment(horizontal="center", vertical="center", wrap_text=True)

FASE_NOME = {"S1": "Semana 1", "F1": "Fase 1 (D1–D30)", "F2": "Fase 2 (D31–D60)", "F3": "Fase 3 (D61–D90)"}
FASE_COR = {"Semana 1": CORAL, "Fase 1 (D1–D30)": TEAL, "Fase 2 (D31–D60)": SLATE, "Fase 3 (D61–D90)": DEEP}
STATUS = ["Não iniciado", "Em andamento", "Concluído", "Bloqueado"]

wb = Workbook()


def title(ws, text, sub=None, width_cols=8):
    ws["A1"] = text
    ws["A1"].font = Font(name=F, bold=True, size=16, color=INK)
    if sub:
        ws["A2"] = sub
        ws["A2"].font = Font(name=F, size=10, color=GRAY, italic=True)
    ws.sheet_view.showGridLines = False


def header(ws, row, labels, widths=None):
    for i, lab in enumerate(labels, start=1):
        c = ws.cell(row=row, column=i, value=lab)
        c.font, c.fill, c.alignment, c.border = H_FONT, H_FILL, CENTER, BORDER
    if widths:
        for i, w in enumerate(widths, start=1):
            ws.column_dimensions[get_column_letter(i)].width = w
    ws.row_dimensions[row].height = 30


def body(ws, r1, r2, c1, c2, center_cols=()):
    for r in range(r1, r2 + 1):
        for c in range(c1, c2 + 1):
            cell = ws.cell(row=r, column=c)
            cell.font = cell.font if cell.font and cell.font.bold else B_FONT
            if cell.font.name != F:
                cell.font = Font(name=F, size=10, color=INK, bold=cell.font.bold)
            cell.border = BORDER
            cell.alignment = CENTER if c in center_cols else WRAP


def mark_input(cell, note=None):
    cell.fill = PatternFill("solid", fgColor=INPUT)
    if note:
        cell.comment = Comment(note, "PayNorte DevSecOps")


# ---------------- Listas (validações e mapeamentos) ----------------
ls = wb.active
ls.title = "Listas"
title(ls, "Listas de apoio", "Usadas nas validações e nos cálculos de risco. Não apagar.")
header(ls, 4, ["Probabilidade", "Valor", "Impacto", "Valor", "Status"], [16, 8, 16, 8, 16])
for i, (p, im) in enumerate(zip(["Baixa", "Média", "Alta"], ["Baixo", "Médio", "Alto"]), start=5):
    ls.cell(row=i, column=1, value=p)
    ls.cell(row=i, column=2, value=i - 4)
    ls.cell(row=i, column=3, value=im)
    ls.cell(row=i, column=4, value=i - 4)
for i, st in enumerate(STATUS, start=5):
    ls.cell(row=i, column=5, value=st)
body(ls, 5, 8, 1, 5, center_cols=(2, 4))

dv_status = lambda: DataValidation(type="list", formula1="=Listas!$E$5:$E$8", allow_blank=True)

# ---------------- Resumo ----------------
rs = wb.create_sheet("Resumo", 0)
title(rs, "PayNorte · Plano DevSecOps de 90 dias",
      "Pronta para a auditoria regulatória sem parar as entregas. Fonte única: plano.json (mesma da apresentação).")
rs.column_dimensions["A"].width = 3
for col, w in zip("BCDEFGH", [30, 14, 14, 16, 14, 16, 4]):
    rs.column_dimensions[col].width = w
rs["B4"] = "Objetivo"
rs["B4"].font = Font(name=F, bold=True, size=11, color=DEEP)
rs["C4"] = ("Chegar à auditoria com controles de acesso, rastreabilidade e gestão de vulnerabilidades "
            "funcionando e gerando a própria evidência, sem congelar o roadmap.")
rs["C4"].font = B_FONT
rs["C4"].alignment = WRAP
rs.merge_cells("C4:G4")
rs.row_dimensions[4].height = 30

rs["B6"] = "Data do D1 (editável)"
rs["B6"].font = Font(name=F, bold=True, size=10, color=INK)
rs["C6"] = dt.date(2027, 1, 4)
rs["C6"].number_format = "dd/mm/yyyy"
rs["C6"].font = B_FONT
mark_input(rs["C6"], "Premissa: início do programa numa segunda-feira. Altere e todas as datas do cronograma se ajustam.")
rs["D6"] = "Data do D90"
rs["D6"].font = Font(name=F, bold=True, size=10, color=INK)
rs["E6"] = "=C6+89"
rs["E6"].number_format = "dd/mm/yyyy"
rs["E6"].font = B_FONT

r0 = 8
rs.cell(row=r0, column=2, value="Andamento por fase").font = Font(name=F, bold=True, size=12, color=DEEP)
labels = ["Fase", "Tarefas", "Concluídas", "Em andamento", "Bloqueadas", "% concluído"]
for i, lab in enumerate(labels):
    c = rs.cell(row=r0 + 1, column=2 + i, value=lab)
    c.font, c.fill, c.alignment, c.border = H_FONT, H_FILL, CENTER, BORDER
CR = "Cronograma"
n_tasks = len(d["tarefas"])
last = 4 + n_tasks  # última linha de tarefas no Cronograma
rng = lambda col: f"{CR}!${col}$5:${col}${last}"
fases = list(FASE_NOME.values())
for i, fase in enumerate(fases):
    r = r0 + 2 + i
    rs.cell(row=r, column=2, value=fase)
    rs.cell(row=r, column=3, value=f'=COUNTIF({rng("B")},B{r})')
    rs.cell(row=r, column=4, value=f'=COUNTIFS({rng("B")},B{r},{rng("M")},"Concluído")')
    rs.cell(row=r, column=5, value=f'=COUNTIFS({rng("B")},B{r},{rng("M")},"Em andamento")')
    rs.cell(row=r, column=6, value=f'=COUNTIFS({rng("B")},B{r},{rng("M")},"Bloqueado")')
    rs.cell(row=r, column=7, value=f"=IF(C{r}=0,0,D{r}/C{r})")
tot = r0 + 2 + len(fases)
rs.cell(row=tot, column=2, value="Total")
for col in "CDEF":
    rs[f"{col}{tot}"] = f"=SUM({col}{r0 + 2}:{col}{tot - 1})"
rs[f"G{tot}"] = f"=IF(C{tot}=0,0,D{tot}/C{tot})"
body(rs, r0 + 2, tot, 2, 7, center_cols=(3, 4, 5, 6, 7))
for r in range(r0 + 2, tot + 1):
    rs[f"G{r}"].number_format = "0%"
for c in range(2, 8):
    rs.cell(row=tot, column=c).font = Font(name=F, bold=True, size=10, color=INK)

r1 = tot + 3
rs.cell(row=r1, column=2, value="Andamento por frente").font = Font(name=F, bold=True, size=12, color=DEEP)
for i, lab in enumerate(["Frente", "Tarefas", "Concluídas", "Em andamento", "Bloqueadas", "% concluído"]):
    c = rs.cell(row=r1 + 1, column=2 + i, value=lab)
    c.font, c.fill, c.alignment, c.border = H_FONT, H_FILL, CENTER, BORDER
frentes = list(d["frentes"].values())
for i, fr in enumerate(frentes):
    r = r1 + 2 + i
    rs.cell(row=r, column=2, value=fr)
    rs.cell(row=r, column=3, value=f'=COUNTIF({rng("C")},B{r})')
    rs.cell(row=r, column=4, value=f'=COUNTIFS({rng("C")},B{r},{rng("M")},"Concluído")')
    rs.cell(row=r, column=5, value=f'=COUNTIFS({rng("C")},B{r},{rng("M")},"Em andamento")')
    rs.cell(row=r, column=6, value=f'=COUNTIFS({rng("C")},B{r},{rng("M")},"Bloqueado")')
    rs.cell(row=r, column=7, value=f"=IF(C{r}=0,0,D{r}/C{r})")
    rs[f"G{r}"].number_format = "0%"
body(rs, r1 + 2, r1 + 1 + len(frentes), 2, 7, center_cols=(3, 4, 5, 6, 7))

r2 = r1 + 3 + len(frentes)
rs.cell(row=r2, column=2, value="Legenda").font = Font(name=F, bold=True, size=12, color=DEEP)
leg = [(INPUT, "Célula editável (data de início, status, valores atuais de KPI)")] + \
      [(FASE_COR[f], f"Barra do Gantt: {f}") for f in fases]
for i, (cor, txt) in enumerate(leg):
    r = r2 + 1 + i
    rs.cell(row=r, column=2).fill = PatternFill("solid", fgColor=cor)
    rs.cell(row=r, column=2).border = BORDER
    rs.cell(row=r, column=3, value=txt).font = B_FONT
rs.cell(row=r2 + len(leg) + 2, column=2,
        value="Abas: Cronograma · Primeira semana · Riscos · Dependências · Evidências · KPIs · Premissas · Trade-offs · Laboratório AWS · Lições · Backlog de postura").font = \
    Font(name=F, size=10, color=GRAY, italic=True)

# ---------------- Cronograma (Gantt) ----------------
cr = wb.create_sheet(CR, 1)
title(cr, "Cronograma — 13 semanas", "Barras pela formatação condicional (Sem. início → Sem. fim). Atualize apenas a coluna Status.")
cols = ["ID", "Fase", "Frente", "Tarefa", "Dono", "Sem. início", "Sem. fim", "Duração (sem)",
        "Início", "Fim", "Depende de", "Entregável", "Status"] + [f"S{i}" for i in range(1, 14)]
widths = [5, 17, 20, 52, 20, 8, 8, 9, 11, 11, 11, 34, 14] + [5] * 13
header(cr, 4, cols, widths)
WK0 = 14  # coluna N = S1
for k in range(13):
    c = cr.cell(row=3, column=WK0 + k, value=f"=Resumo!$C$6+{k}*7")
    c.number_format = "dd/mm"
    c.font = Font(name=F, size=8, color=GRAY)
    c.alignment = CENTER
cr.cell(row=3, column=WK0 - 1, value="Início da semana →").font = Font(name=F, size=8, color=GRAY, italic=True)
cr.cell(row=3, column=WK0 - 1).alignment = Alignment(horizontal="right")

for i, t in enumerate(d["tarefas"]):
    r = 5 + i
    vals = [t["id"], FASE_NOME[t["fase"]], d["frentes"][t["frente"]], t["tarefa"], t["dono"], t["ini"], t["fim"],
            f"=G{r}-F{r}+1", f"=Resumo!$C$6+(F{r}-1)*7", f"=Resumo!$C$6+G{r}*7-1", t["dep"] or "—", t["entrega"],
            "Não iniciado"]
    for j, v in enumerate(vals, start=1):
        cr.cell(row=r, column=j, value=v)
    cr[f"I{r}"].number_format = "dd/mm/yyyy"
    cr[f"J{r}"].number_format = "dd/mm/yyyy"
    mark_input(cr[f"M{r}"])
    for k in range(13):
        cr.cell(row=r, column=WK0 + k).border = BORDER
body(cr, 5, last, 1, 13, center_cols=(1, 6, 7, 8, 9, 10, 11, 13))
for r in range(5, last + 1):
    mark_input(cr[f"M{r}"])
cr[f"M5"].comment = Comment("Status editável: Não iniciado, Em andamento, Concluído ou Bloqueado. O Resumo recalcula sozinho.",
                            "PayNorte DevSecOps")
dv = dv_status()
cr.add_data_validation(dv)
dv.add(f"M5:M{last}")

gantt = f"{get_column_letter(WK0)}5:{get_column_letter(WK0 + 12)}{last}"
first = get_column_letter(WK0)
for fase, cor in FASE_COR.items():
    formula = (f'AND(COLUMN({first}5)-COLUMN(${first}$5)+1>=$F5,'
               f'COLUMN({first}5)-COLUMN(${first}$5)+1<=$G5,$B5="{fase}")')
    cr.conditional_formatting.add(gantt, FormulaRule(formula=[formula], fill=cf_fill(cor), stopIfTrue=True))
cr.conditional_formatting.add(f"M5:M{last}", CellIsRule(operator="equal", formula=['"Concluído"'],
                                                       fill=cf_fill("D9F2EC"), font=Font(name=F, color=TEAL, bold=True)))
cr.conditional_formatting.add(f"M5:M{last}", CellIsRule(operator="equal", formula=['"Bloqueado"'],
                                                       fill=cf_fill("FDECE7"), font=Font(name=F, color=CORAL, bold=True)))
cr.freeze_panes = "E5"
cr.auto_filter.ref = f"A4:M{last}"

# ---------------- Primeira semana ----------------
ps = wb.create_sheet("Primeira semana")
title(ps, "Primeira semana — o que e por quê", "Estancar o sangramento e começar a gerar evidência, sem mudar o fluxo dos desenvolvedores.")
header(ps, 4, ["Quando", "Ação", "Por quê", "Evidência gerada", "Status"], [10, 46, 58, 40, 14])
evid = ["Ata do kick-off; aprovação registrada", "Trilha CloudTrail/Config ativa (data de início registrada)",
        "Relatório gitleaks + registro de rotação de cada segredo", "IAM Credential Report antes/depois",
        "Web ACL e logs do WAF; regra de bloqueio do Actuator", "Relatório de vulnerabilidades por repositório (baseline)",
        "Regras em BLOCK versionadas; apresentação do diagnóstico"]
for i, x in enumerate(d["primeira_semana"]):
    r = 5 + i
    for j, v in enumerate([x["dia"], x["acao"], x["porque"], evid[i], "Não iniciado"], start=1):
        ps.cell(row=r, column=j, value=v)
body(ps, 5, 4 + len(d["primeira_semana"]), 1, 5, center_cols=(1, 5))
for r in range(5, 5 + len(d["primeira_semana"])):
    mark_input(ps[f"E{r}"])
dv2 = dv_status()
ps.add_data_validation(dv2)
dv2.add(f"E5:E{4 + len(d['primeira_semana'])}")

# ---------------- Riscos ----------------
rk = wb.create_sheet("Riscos")
title(rk, "Matriz de riscos", "Score = probabilidade × impacto (1–3 cada). Nível: Alto ≥ 6, Médio ≥ 3. Probabilidade e impacto são editáveis.")
header(rk, 4, ["ID", "Risco", "Probabilidade", "Impacto", "P", "I", "Score", "Nível", "Mitigação", "Dono"],
       [6, 40, 13, 11, 5, 5, 7, 9, 62, 14])
nr = len(d["riscos"])
for i, x in enumerate(d["riscos"]):
    r = 5 + i
    vals = [x["id"], x["risco"], x["prob"], x["impacto"],
            f"=INDEX(Listas!$B$5:$B$7,MATCH(C{r},Listas!$A$5:$A$7,0))",
            f"=INDEX(Listas!$D$5:$D$7,MATCH(D{r},Listas!$C$5:$C$7,0))",
            f"=E{r}*F{r}", f'=IF(G{r}>=6,"Alto",IF(G{r}>=3,"Médio","Baixo"))', x["mitigacao"], x["dono"]]
    for j, v in enumerate(vals, start=1):
        rk.cell(row=r, column=j, value=v)
    mark_input(rk[f"C{r}"])
    mark_input(rk[f"D{r}"])
body(rk, 5, 4 + nr, 1, 10, center_cols=(1, 3, 4, 5, 6, 7, 8))
for r in range(5, 5 + nr):
    mark_input(rk[f"C{r}"])
    mark_input(rk[f"D{r}"])
dvp = DataValidation(type="list", formula1="=Listas!$A$5:$A$7")
dvi = DataValidation(type="list", formula1="=Listas!$C$5:$C$7")
rk.add_data_validation(dvp)
rk.add_data_validation(dvi)
dvp.add(f"C5:C{4 + nr}")
dvi.add(f"D5:D{4 + nr}")
for val, cor, fc in [("Alto", "FDECE7", CORAL), ("Médio", "FFF6E8", "B7791F"), ("Baixo", "D9F2EC", TEAL)]:
    rk.conditional_formatting.add(f"H5:H{4 + nr}", CellIsRule(operator="equal", formula=[f'"{val}"'],
                                  fill=cf_fill(cor), font=Font(name=F, bold=True, color=fc)))
rk.freeze_panes = "C5"

# ---------------- Dependências ----------------
dp = wb.create_sheet("Dependências")
title(dp, "Dependências externas", "O que o programa precisa de outras áreas, e quando. 'Tarefas impactadas' lista quem espera por ela.")
header(dp, 4, ["ID", "Dependência", "De quem", "Necessária em", "Tarefas impactadas", "Status"], [6, 62, 22, 14, 22, 14])
for i, x in enumerate(d["dependencias"]):
    r = 5 + i
    impacted = ", ".join(str(t["id"]) for t in d["tarefas"] if x["id"] in [p.strip() for p in t["dep"].split(",")])
    for j, v in enumerate([x["id"], x["dependencia"], x["de_quem"], x["quando"], impacted or "—", "Não iniciado"], start=1):
        dp.cell(row=r, column=j, value=v)
body(dp, 5, 4 + len(d["dependencias"]), 1, 6, center_cols=(1, 4, 5, 6))
for r in range(5, 5 + len(d["dependencias"])):
    mark_input(dp[f"F{r}"])
dv3 = dv_status()
dp.add_data_validation(dv3)
dv3.add(f"F5:F{4 + len(d['dependencias'])}")

# ---------------- Evidências ----------------
ev = wb.create_sheet("Evidências")
title(ev, "Matriz de evidências para a auditoria", "Cada controle gera a própria evidência; 'Automática' alimenta o KPI de evidência automática.")
header(ev, 4, ["Requisito", "Controle", "Evidência", "Onde fica", "Frequência", "Dono", "Automática", "Ligação com a demo (Parte 1)"],
       [20, 34, 44, 30, 12, 14, 11, 40])
EVID = [
    ("Controle de acesso", "Acesso humano só via SSO com MFA", "Configuração do Identity Center; relatório de usuários e atribuições", "Identity Center; export no bucket WORM", "Mensal", "DevSecOps", "Sim", "—"),
    ("Controle de acesso", "Nenhum usuário IAM com chave longa", "Regras Config access-keys-rotated, iam-user-no-policies = COMPLIANT; Credential Report", "AWS Config / Security Hub", "Contínua", "DevSecOps", "Sim", "Pipeline usa OIDC: nenhum segredo AWS no CI"),
    ("Controle de acesso", "Menor privilégio e segregação dev/hml/prod", "Permission sets e SCPs versionados", "Git (infra/aws/terraform)", "Por mudança", "DevSecOps", "Sim", "—"),
    ("Controle de acesso", "Acesso a produção temporário e aprovado", "Ticket de aprovação + evento no CloudTrail com sessão de 1h", "CloudTrail + ferramenta de aprovação", "Por evento", "SRE", "Sim", "—"),
    ("Controle de acesso", "Mudança em produção só por pipeline", "PR aprovado + execução do pipeline + sync do ArgoCD", "GitHub/Bitbucket + ArgoCD", "Por deploy", "Squads", "Sim", "ArgoCD selfHeal desfaz mudança manual"),
    ("Controle de acesso", "Actuator protegido", "Teste automatizado de autenticação do Actuator em todo build", "Artefato do pipeline", "Por build", "Squads", "Sim", "PixApiSecurityTests"),
    ("Rastreabilidade", "Trilha de auditoria íntegra", "CloudTrail multi-região com validação de integridade em bucket com Object Lock", "Conta Log Archive (S3 WORM)", "Contínua", "SRE", "Sim", "—"),
    ("Rastreabilidade", "Origem de cada versão em produção", "Commit → PR → pipeline → digest → deploy (links cruzados)", "Git + ECR + ArgoCD", "Por deploy", "DevSecOps", "Sim", "Imagem publicada pelo mesmo ID escaneado"),
    ("Rastreabilidade", "Integridade da imagem", "Assinatura cosign + digest imutável; admissão só de registry confiável", "ECR + Rekor + Kyverno", "Por build", "DevSecOps", "Sim", "Kyverno recusa :latest/registry externo"),
    ("Rastreabilidade", "Quem consultou cada chave Pix", "Log AUDIT da aplicação (cliente, hash da chave, resultado), sem PII", "CloudWatch Logs / SIEM", "Contínua", "Squad Pix", "Sim", "Log pix.key.lookup"),
    ("Gestão de vulnerabilidades", "Toda mudança passa por scan", "Checks obrigatórios do PR: gitleaks, SCA, IaC, imagem", "GitHub/Bitbucket", "Por PR", "DevSecOps", "Sim", "PR com Log4Shell barrado"),
    ("Gestão de vulnerabilidades", "SLA por severidade", "Política (SECURITY.md) + relatório de tempo de correção", "Repositório + painel", "Semanal", "DevSecOps", "Não", "Gate CRITICAL bloqueia; HIGH em relatório"),
    ("Gestão de vulnerabilidades", "Inventário de componentes", "SBOM CycloneDX por build (app e imagem), atestado", "Artefatos do pipeline + ECR", "Por build", "DevSecOps", "Sim", "Artefatos sbom-image e test-results-and-sbom"),
    ("Gestão de vulnerabilidades", "Exceções controladas", ".trivyignore com dono, motivo e expiração, aprovado via CODEOWNERS", "Git", "Por exceção", "Segurança", "Não", "—"),
    ("Gestão de vulnerabilidades", "Postura em produção", "Security Hub (FSBP + CIS), ECR scan on push, GuardDuty", "Conta Security", "Contínua", "Segurança", "Sim", "—"),
    ("Resposta a incidente", "Runbook testado", "Registro do tabletop trimestral da API Pix", "Wiki / ticket", "Trimestral", "SRE", "Não", "docs/runbook-incidente-pix.md"),
]
for i, row in enumerate(EVID):
    for j, v in enumerate(row, start=1):
        ev.cell(row=5 + i, column=j, value=v)
nev = 4 + len(EVID)
body(ev, 5, nev, 1, 8, center_cols=(5, 7))
dve = DataValidation(type="list", formula1='"Sim,Não"')
ev.add_data_validation(dve)
dve.add(f"G5:G{nev}")
for r in range(5, nev + 1):
    mark_input(ev[f"G{r}"])
ev.freeze_panes = "C5"

# ---------------- KPIs ----------------
kp = wb.create_sheet("KPIs")
title(kp, "Indicadores", "Metas por marco. 'Valor atual' é preenchido no rito semanal; o último KPI é calculado da aba Evidências.")
header(kp, 4, ["Indicador", "Meta D30", "Meta D60", "Meta D90", "Valor atual", "Fonte da medição"], [46, 18, 22, 18, 13, 56])
FONTE = {
    "Acessos humanos à AWS via SSO + MFA": "IAM Identity Center + IAM Credential Report",
    "Usuários IAM humanos com chave de acesso": "IAM Credential Report; regra Config access-keys-rotated",
    "Repositórios com pipeline e gates": "Inventário de pipelines (API do Bitbucket/GitHub)",
    "CVEs críticas em produção abertas há mais de 7 dias": "Trivy/Inspector + scan do ECR; painel de vulnerabilidades",
    "Imagens em produção rodando como root": "Relatórios de política do Kyverno + Trivy",
    "Reinícios por OOMKilled por semana": "kube-state-metrics (last_terminated_reason=OOMKilled)",
    "Tráfego da API Pix inspecionado pelo WAF": "Métricas do WAF × RequestCount do ALB",
    "Controles com evidência automática": "Aba Evidências (coluna Automática)",
}
for i, k in enumerate(d["kpis"]):
    r = 5 + i
    for j, v in enumerate([k["kpi"], k["d30"], k["d60"], k["d90"], None, FONTE.get(k["kpi"], "")], start=1):
        kp.cell(row=r, column=j, value=v)
    if k["kpi"] == "Controles com evidência automática":
        kp[f"E{r}"] = f'=COUNTIF(Evidências!$G$5:$G${nev},"Sim")/COUNTA(Evidências!$G$5:$G${nev})'
        kp[f"E{r}"].number_format = "0%"
    else:
        mark_input(kp[f"E{r}"])
body(kp, 5, 4 + len(d["kpis"]), 1, 6, center_cols=(2, 3, 4, 5))
for i, k in enumerate(d["kpis"]):
    if k["kpi"] != "Controles com evidência automática":
        mark_input(kp[f"E{5 + i}"])

# ---------------- Premissas ----------------
pm = wb.create_sheet("Premissas")
title(pm, "Premissas", "Explícitas, como pede o case. Se uma não se confirmar, a alternativa está na matriz de riscos.")
header(pm, 4, ["#", "Premissa", "Confirmada?"], [5, 110, 13])
for i, p in enumerate(d["premissas"]):
    pm.cell(row=5 + i, column=1, value=i + 1)
    pm.cell(row=5 + i, column=2, value=p)
    pm.cell(row=5 + i, column=3, value="A confirmar")
body(pm, 5, 4 + len(d["premissas"]), 1, 3, center_cols=(1, 3))
for r in range(5, 5 + len(d["premissas"])):
    mark_input(pm[f"C{r}"])
dvc = DataValidation(type="list", formula1='"A confirmar,Sim,Não"')
pm.add_data_validation(dvc)
dvc.add(f"C5:C{4 + len(d['premissas'])}")

# ---------------- Trade-offs ----------------
tf = wb.create_sheet("Trade-offs")
title(tf, "Trade-offs para decisão executiva", "O que escolhemos, o que ganhamos e o que aceitamos pagar.")
header(tf, 4, ["Tema", "Opções", "Decisão", "Ganhamos", "Pagamos"], [20, 36, 50, 30, 34])
for i, t in enumerate(d["tradeoffs"]):
    for j, v in enumerate([t["tema"], t["opcoes"], t["decisao"], t["ganho"], t["custo"]], start=1):
        tf.cell(row=5 + i, column=j, value=v)
body(tf, 5, 4 + len(d["tradeoffs"]), 1, 5)
r = 6 + len(d["tradeoffs"])
tf.cell(row=r, column=1, value="Decisões pedidas à diretoria").font = Font(name=F, bold=True, size=12, color=DEEP)
for i, x in enumerate(d["decisoes"]):
    tf.cell(row=r + 1 + i, column=1, value=f"{i + 1}.").font = B_FONT
    tf.cell(row=r + 1 + i, column=2, value=x).font = B_FONT

# ---------------- Laboratório AWS (evidência real) ----------------
lb = wb.create_sheet("Laboratório AWS")
title(lb, "Laboratório AWS — controles aplicados e verificados",
      "Aplicado como código (Terraform) em 3 contas reais da organização. Datas: 01–02/12/2026.")
header(lb, 4, ["Controle", "Onde", "Evidência", "Como foi verificado"], [30, 30, 70, 44])
for i, x in enumerate(d["laboratorio"]):
    for j, v in enumerate([x["controle"], x["onde"], x["evidencia"], x["verificacao"]], start=1):
        lb.cell(row=5 + i, column=j, value=v)
body(lb, 5, 4 + len(d["laboratorio"]), 1, 4)

# ---------------- Lições do ambiente real ----------------
li = wb.create_sheet("Lições")
title(li, "O que o ambiente real ensinou", "Cada falha do laboratório virou código e um controle mais forte (corrigida por PR com os gates).")
header(li, 4, ["#", "Sintoma", "Causa", "Correção", "Ganho"], [5, 38, 42, 42, 34])
for i, x in enumerate(d["licoes"]):
    for j, v in enumerate([i + 1, x["sintoma"], x["causa"], x["correcao"], x["ganho"]], start=1):
        li.cell(row=5 + i, column=j, value=v)
body(li, 5, 4 + len(d["licoes"]), 1, 5, center_cols=(1,))

# ---------------- Backlog de postura (Security Hub) ----------------
bp = wb.create_sheet("Backlog de postura")
title(bp, "Backlog de postura — controles do Security Hub ainda não atendidos",
      "Os de custo zero já foram aplicados (módulo account-baseline). Custos qualitativos: validar no AWS Pricing Calculator.")
header(bp, 4, ["Item", "Controle", "Por que importa", "Custo", "Prioridade", "Decisão"], [34, 18, 46, 34, 16, 16])
for i, x in enumerate(d["backlog_postura"]):
    for j, v in enumerate([x["item"], x["controle"], x["por_que"], x["custo"], x["prioridade"], "A decidir"], start=1):
        bp.cell(row=5 + i, column=j, value=v)
nbp = 4 + len(d["backlog_postura"])
body(bp, 5, nbp, 1, 6, center_cols=(5, 6))
dvd = DataValidation(type="list", formula1='"A decidir,Aprovado,Adiado,Recusado"')
bp.add_data_validation(dvd)
dvd.add(f"F5:F{nbp}")
for r in range(5, nbp + 1):
    mark_input(bp[f"F{r}"])

for ws in wb.worksheets:  # impressão: paisagem, ajustar à largura da página
    ws.page_setup.orientation = "landscape"
    ws.page_setup.paperSize = ws.PAPERSIZE_A4
    ws.page_setup.fitToWidth = 1
    ws.page_setup.fitToHeight = 0
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.print_options.horizontalCentered = True
    ws.page_margins.left = ws.page_margins.right = 0.4
cr.print_title_rows = "4:4"

wb.move_sheet("Listas", offset=len(wb.sheetnames))
for ws in wb.worksheets:
    ws.sheet_properties.tabColor = {"Resumo": DEEP, "Cronograma": TEAL, "Riscos": CORAL, "Listas": "BBBBBB"}.get(ws.title, MINT)
wb.properties.creator = "PayNorte DevSecOps"
wb.properties.title = "Plano DevSecOps de 90 dias"
wb.save(OUT)
print("ok", OUT)
