"""Generate the Tableau workbook from the CSV marts.
Default output is a packaged workbook, dashboard/lending_club_portfolio.twbx, with each
mart embedded as a Tableau Hyper extract (Tableau Public only saves extract-based
workbooks). Needs: pip install tableauhyperapi
Usage: python3 scripts/build_tableau_workbook.py [--twb /absolute/path/to/marts]
  --twb  writes a plain .twb with live text-file connections instead (no extracts)"""
import sys, pathlib
from xml.sax.saxutils import escape, quoteattr as qa

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAC_MARTS = "/Users/nisargpatel/Desktop/Portfolio/Projects/Lending Club loan BI case study/marts"
PACKAGED = not (len(sys.argv) > 1 and sys.argv[1] == "--twb")
MARTS = sys.argv[2] if (not PACKAGED and len(sys.argv) > 2) else (MAC_MARTS if not PACKAGED else "Data/marts")
OUT = ROOT / "dashboard" / "lending_club_portfolio.twb"
W, H = 1400, 900                       # dashboard size in px

# ------------------------------------------------------------------ data sources
AGG = [("Loans","integer"),("Funded Amount","real"),("Rate x Funded","real"),("Interest Received","real"),
       ("Late Fees","real"),("Net Credit Loss","real"),("Bad Loans","integer"),("Bad 18m","integer"),
       ("Eligible 18m","integer"),("Matured Loans","integer"),("Matured Bad Loans","integer"),
       ("Matured Funded","real"),("Matured Net Return","real")]
SOURCES = {
 "portfolio": [("Issue Quarter","date"),("Issue Year","integer"),("Grade","string"),("Term","string"),
               ("Purpose","string"),("State","string"),("State Name","string"),("Region","string")] + AGG,
 "borrower":  [("Issue Quarter","date"),("Issue Year","integer"),("Grade","string"),("Term","string"),
               ("Income Band","string"),("Income Band Order","integer"),("DTI Band","string"),
               ("DTI Band Order","integer"),("FICO Band","string"),("FICO Band Order","integer")] + AGG,
 "vintage_curves": [("Issue Quarter","date"),("Vintage","string"),("Vintage Year","integer"),("Grade","string"),
               ("Term","string"),("Months on Book","integer"),("Loans","integer"),("Year Point Complete","integer"),
               ("Cumulative Bad Loans","integer")],
 "policy_scenarios": [("Lens","string"),("Rule","string"),("Pct Loans Declined","real"),("Losses Avoided $M","real"),
               ("Interest Forgone $M","real"),("Net Impact $M","real"),("Bad Rate Kept %","real"),("Bad Rate All %","real")],
}
DIM_NUMERIC = {"Issue Year","Vintage Year","Months on Book","Year Point Complete",
               "Income Band Order","DTI Band Order","FICO Band Order"}

P_YEAR, P_GRADE, P_TERM = "[Parameters].[Parameter 1]", "[Parameters].[Parameter 2]", "[Parameters].[Parameter 3]"
FILTER_FORMULA = (f"({P_YEAR} = 0 OR [Issue Year] = {P_YEAR}) AND "
                  f"({P_GRADE} = 'All' OR [Grade] = {P_GRADE}) AND ({P_TERM} = 'All' OR [Term] = {P_TERM})")
AGG_CALCS = [  # (id, caption, formula, format)
 ("c_loans",    "Loans (K)",            "SUM([Loans]) / 1000", "n#,##0.0K"),
 ("c_funded",   "Funded ($B)",          "SUM([Funded Amount]) / 1e9", "n$#,##0.00B"),
 ("c_funded_m", "Funded ($M)",          "SUM([Funded Amount]) / 1e6", "n$#,##0"),
 ("c_int",      "Interest Received ($B)", "SUM([Interest Received]) / 1e9", "n$#,##0.00B"),
 ("c_loss",     "Net Credit Loss ($B)", "SUM([Net Credit Loss]) / 1e9", "n$#,##0.00B"),
 ("c_rate",     "Avg Interest Rate",    "SUM([Rate x Funded]) / SUM([Funded Amount]) / 100", "p0.00%"),
 ("c_bad18",    "Bad Rate within 18m",  "SUM([Bad 18m]) / SUM([Eligible 18m])", "p0.00%"),
 ("c_life",     "Lifetime Bad Rate (matured)", "SUM([Matured Bad Loans]) / SUM([Matured Loans])", "p0.00%"),
 ("c_yield",    "Risk-adj Return (matured)", "SUM([Matured Net Return]) / SUM([Matured Funded])", "p0.00%"),
 ("c_filter",   "Dashboard Filter",     FILTER_FORMULA, None),
]
CALCS = {"portfolio": AGG_CALCS, "borrower": AGG_CALCS,
 "vintage_curves": [("c_cum", "Cumulative Bad Rate", "SUM([Cumulative Bad Loans]) / SUM([Loans])", "p0.0%"),
                    ("c_filter", "Dashboard Filter",
                     f"({P_GRADE} = 'All' OR [Grade] = {P_GRADE}) AND ({P_TERM} = 'All' OR [Term] = {P_TERM})", None)],
 "policy_scenarios": []}

def ds_name(s): return f"federated.{s}"

def extract_xml(src):
    if not PACKAGED:
        return ""
    return f"""      <extract count='-1' enabled='true' units='records'>
        <connection access_mode='readonly' authentication='auth-none' author-locale='en_US' class='hyper' dbname='Data/Extracts/{src}.hyper' default-settings='yes' schema='Extract' sslmode='' tablename='Extract' update-time='11/25/2026 12:00:00 PM' username='tableau_internal_user'>
          <relation name='Extract' table='[Extract].[Extract]' type='table' />
        </connection>
      </extract>"""

def build_hyper(src, csv_path, out_path):
    from tableauhyperapi import (HyperProcess, Telemetry, Connection, CreateMode, TableDefinition,
                                 SqlType, TableName, escape_string_literal)
    tmap = {"string": SqlType.text(), "integer": SqlType.big_int(), "real": SqlType.double(), "date": SqlType.date()}
    table = TableDefinition(TableName("Extract", "Extract"),
                            [TableDefinition.Column(n, tmap[t]) for n, t in SOURCES[src]])
    with HyperProcess(Telemetry.DO_NOT_SEND_USAGE_DATA_TO_TABLEAU) as hp:
        with Connection(hp.endpoint, str(out_path), CreateMode.CREATE_AND_REPLACE) as c:
            c.catalog.create_schema("Extract")
            c.catalog.create_table(table)
            n = c.execute_command(f"COPY {table.table_name} FROM {escape_string_literal(str(csv_path))} WITH (format csv, NULL '', delimiter ',', header)")
    return n

def datasource_xml(src):
    cols = SOURCES[src]
    rel_cols = "\n".join(f"            <column datatype='{t}' name={qa(n)} ordinal='{i}' />" for i, (n, t) in enumerate(cols))
    meta = []
    for n, t in cols:
        if t in ("string", "date") or n in DIM_NUMERIC:
            role, typ = "dimension", ("ordinal" if t in ("integer", "date") else "nominal")
        else:
            role, typ = "measure", "quantitative"
        extra = " semantic-role='[State].[Name]'" if n == "State" else ""
        if n == "Issue Quarter": extra += " caption='Issue Date'"
        meta.append(f"      <column datatype='{t}' name={qa('['+n+']')} role='{role}' type='{typ}'{extra} />")
    for cid, cap, f, fmt in CALCS[src]:
        dt = "boolean" if cid == "c_filter" else "real"
        role, typ = ("dimension", "nominal") if cid == "c_filter" else ("measure", "quantitative")
        fmt_attr = f" default-format={qa(fmt)}" if fmt else ""
        meta.append(f"      <column caption={qa(cap)} datatype='{dt}'{fmt_attr} name='[{cid}]' role='{role}' type='{typ}'>\n"
                    f"        <calculation class='tableau' formula={qa(f)} />\n      </column>")
    return f"""    <datasource caption={qa(src)} inline='true' name='{ds_name(src)}' version='18.1'>
      <connection class='federated'>
        <named-connections>
          <named-connection caption={qa(src)} name='textscan.{src}'>
            <connection class='textscan' directory={qa(MARTS)} filename='{src}.csv' password='' server='' />
          </named-connection>
        </named-connections>
        <relation connection='textscan.{src}' name='{src}.csv' table='[{src}#csv]' type='table'>
          <columns character-set='UTF-8' header='yes' locale='en_US' separator=','>
{rel_cols}
          </columns>
        </relation>
      </connection>
{chr(10).join(meta)}
{extract_xml(src)}
    </datasource>"""

def members(vals, quote):
    out = []
    for v, alias in vals:
        val = f"&quot;{v}&quot;" if quote else str(v)
        out.append(f"        <member {'alias='+qa(alias)+' ' if alias else ''}value='{val}' />")
    return "\n".join(out)

PARAMS = f"""    <datasource hasconnection='false' inline='true' name='Parameters' version='18.1'>
      <aliases enabled='yes' />
      <column caption='Vintage Year' datatype='integer' name='[Parameter 1]' param-domain-type='list' role='measure' type='quantitative' value='0'>
        <calculation class='tableau' formula='0' />
        <members>
{members([(0,'All years')] + [(y,None) for y in range(2007,2019)], False)}
        </members>
      </column>
      <column caption='Grade' datatype='string' name='[Parameter 2]' param-domain-type='list' role='measure' type='nominal' value='&quot;All&quot;'>
        <calculation class='tableau' formula='&quot;All&quot;' />
        <members>
{members([(g,None) for g in ['All','A','B','C','D','E','F','G']], True)}
        </members>
      </column>
      <column caption='Term' datatype='string' name='[Parameter 3]' param-domain-type='list' role='measure' type='nominal' value='&quot;All&quot;'>
        <calculation class='tableau' formula='&quot;All&quot;' />
        <members>
{members([(t,None) for t in ['All','36 months','60 months']], True)}
        </members>
      </column>
    </datasource>"""

# ------------------------------------------------------------------ worksheets
def F(src, inst): return f"[{ds_name(src)}].[{inst}]"

def dep_xml(src, insts):
    """insts: list of (field, derivation, prefix, type) -> column + column-instance entries"""
    cols, seen = [], set()
    allcols = dict(SOURCES[src]); calcs = {c[0]: c for c in CALCS[src]}
    for field, deriv, pre, typ in insts:
        if field not in seen:
            seen.add(field)
            if field in calcs:
                cid, cap, f, fmt = calcs[field]
                dt = "boolean" if cid == "c_filter" else "real"
                role, t = ("dimension", "nominal") if cid == "c_filter" else ("measure", "quantitative")
                fmt_attr = f" default-format={qa(fmt)}" if fmt else ""
                cols.append(f"            <column caption={qa(cap)} datatype='{dt}'{fmt_attr} name='[{cid}]' role='{role}' type='{t}'>"
                            f"<calculation class='tableau' formula={qa(f)} /></column>")
            else:
                dt = allcols[field]
                if dt in ("string", "date") or field in DIM_NUMERIC:
                    role, t = "dimension", ("ordinal" if dt in ("integer", "date") else "nominal")
                else:
                    role, t = "measure", "quantitative"
                extra = " semantic-role='[State].[Name]'" if field == "State" else ""
                cols.append(f"            <column datatype='{dt}' name={qa('['+field+']')} role='{role}' type='{t}'{extra} />")
    ci = []
    for field, deriv, pre, typ in insts:
        suffix = {"nominal": "nk", "ordinal": "ok", "quantitative": "qk"}[typ]
        ci.append(f"            <column-instance column={qa('['+field+']')} derivation='{deriv}' name={qa(f'[{pre}:{field}:{suffix}]')} pivot='key' type='{typ}' />")
    return "\n".join(cols + ci)

def inst(field, deriv, pre, typ):
    suffix = {"nominal": "nk", "ordinal": "ok", "quantitative": "qk"}[typ]
    return (field, deriv, pre, typ), f"{pre}:{field}:{suffix}"

N  = lambda f: inst(f, "None", "none", "nominal")
O  = lambda f: inst(f, "None", "none", "ordinal")
QC = lambda f: inst(f, "None", "none", "quantitative")     # continuous dimension
U  = lambda c: inst(c, "User", "usr", "quantitative")     # aggregated calc
S  = lambda f: inst(f, "Sum", "sum", "quantitative")
MN = lambda f: inst(f, "Min", "min", "quantitative")
TQ = lambda f: inst(f, "Quarter-Trunc", "tqr", "quantitative")

def worksheet(name, src, rows=(), cols=(), mark="Bar", color=None, text=None, label=False,
              extra_insts=(), sorts=(), filters=(), title=None, font=None, tooltip=None, header_widths=()):
    insts = []; 
    def add(x):
        insts.append(x[0]); return F(src, x[1])
    rows_s = " / ".join(add(r) for r in rows) if rows else ""
    cols_s = " / ".join(add(c) for c in cols) if cols else ""
    enc = []
    if color: enc.append(f"<color column='{add(color)}' />")
    if text:  enc.append(f"<text column='{add(text)}' />")
    meas = [c for c in list(cols) if c[0][3] == "quantitative" and c[0][1] in ("User","Sum")]
    multi = label and not text and len(meas) > 1
    if label and not text and not multi:
        m1 = [c for c in list(cols)+list(rows) if c[0][3] == "quantitative" and c[0][1] in ("User","Sum")]
        if m1: enc.append(f"<text column='{F(src, m1[-1][1])}' />")
    if tooltip: enc.append(f"<tooltip column='{add(tooltip)}' />")
    for e in extra_insts: add(e)
    flt = []
    fcalc = [c for c in CALCS[src] if c[0] == "c_filter"]
    if fcalc:
        k = add(N("c_filter"))
        flt.append(f"""        <filter class='categorical' column='{k}'>
          <groupfilter function='member' level='[{N("c_filter")[1]}]' member='true' user:ui-domain='database' user:ui-enumeration='inclusive' user:ui-marker='enumerate' />
        </filter>""")
    for fx in filters: flt.append(fx(add))
    srt = "\n".join(s(add) for s in sorts)
    hw = "".join(f"<format attr='width' field='{add(h)}' value='{w}' />" for h, w in header_widths)
    lab = "<format attr='mark-labels-show' value='true' />" if (label or text) else ""
    fs = font or ""
    extra_panes = ""
    if multi:
        for i, m in enumerate(meas, 1):
            fld = F(src, m[1])
            extra_panes += (f"          <pane id='{i}' selection-relaxation-option='selection-relaxation-allow' x-axis-name='{fld}'>"
                            f"<view><breakdown value='auto' /></view><mark class='{mark}' /><encodings><text column='{fld}' /></encodings>"
                            f"<style><style-rule element='mark'><format attr='mark-labels-show' value='true' /><format attr='mark-color' value='#2E5C8A' /></style-rule></style></pane>\n")
    ttl = f"<layout-options><title><formatted-text><run bold='true' fontsize='11'>{escape(title)}</run></formatted-text></title></layout-options>" if title else ""
    return f"""    <worksheet name={qa(name)}>
      {ttl}
      <table>
        <view>
          <datasources>
            <datasource caption={qa(src)} name='{ds_name(src)}' />
            <datasource name='Parameters' />
          </datasources>
          <datasource-dependencies datasource='{ds_name(src)}'>
{dep_xml(src, insts)}
          </datasource-dependencies>
{chr(10).join(flt)}
          {srt}
          <aggregation value='true' />
        </view>
        <style>
          <style-rule element='mark'>{lab}</style-rule>
          {fs}
          {"<style-rule element='header'>" + hw + "</style-rule>" if hw else ""}
        </style>
        <panes>
          <pane selection-relaxation-option='selection-relaxation-allow'>
            <view><breakdown value='auto' /></view>
            <mark class='{mark}' />
            <encodings>{''.join(enc)}</encodings>
            <style><style-rule element='mark'>{lab}<format attr='mark-color' value='#2E5C8A' /></style-rule></style>
          </pane>
{extra_panes}
        </panes>
        <rows>{rows_s}</rows>
        <cols>{cols_s}</cols>
      </table>
      <simple-id uuid='{{{name_uuid(name)}}}' />
    </worksheet>"""

import uuid
def name_uuid(n): return str(uuid.uuid5(uuid.NAMESPACE_DNS, "lc-" + n)).upper()

def sort_by(dim, meas, direction):
    return lambda add: f"<sort class='computed' column='{add(dim)}' direction='{direction}' using='{add(meas)}' />"

def eq_filter(field, value, src):
    def f(add):
        k = add(N(field)) if not field in DIM_NUMERIC else add(O(field))
        lvl = N(field)[1] if not field in DIM_NUMERIC else O(field)[1]
        v = f"&quot;{value}&quot;" if isinstance(value, str) else str(value)
        return f"""        <filter class='categorical' column='{k}'>
          <groupfilter function='member' level='[{lvl}]' member='{v}' user:ui-domain='database' user:ui-enumeration='inclusive' user:ui-marker='enumerate' />
        </filter>"""
    return f

def exclude_filter(field, value):
    def f(add):
        k = add(N(field)); lvl = N(field)[1]
        return f"""        <filter class='categorical' column='{k}'>
          <groupfilter function='except' user:ui-domain='database' user:ui-enumeration='exclusive' user:ui-marker='enumerate'>
            <groupfilter function='level-members' level='[{lvl}]' />
            <groupfilter function='member' level='[{lvl}]' member='&quot;{value}&quot;' />
          </groupfilter>
        </filter>"""
    return f

def range_filter(field, lo, hi):
    def f(add):
        k = add(O(field))
        return f"""        <filter class='categorical' column='{k}'>
          <groupfilter function='union' user:ui-domain='database' user:ui-enumeration='inclusive' user:ui-marker='enumerate'>
            {''.join(f"<groupfilter function='member' level='[{O(field)[1]}]' member='{y}' />" for y in range(lo, hi+1))}
          </groupfilter>
        </filter>"""
    return f

KPI_FONT = "<style-rule element='cell'><format attr='font-size' value='22' /><format attr='font-weight' value='bold' /><format attr='color' value='#1F3B57' /></style-rule>"
sheets = []
def kpi(name, calc, src="portfolio"):
    sheets.append(worksheet(name, src, mark="Text", text=U(calc), title=name.replace("KPI ", ""), font=KPI_FONT))

# Page 1: overview
kpi("KPI Loans (thousands)", "c_loans"); kpi("KPI Funded", "c_funded"); kpi("KPI Interest Received", "c_int")
kpi("KPI Net Credit Loss", "c_loss"); kpi("KPI Avg Interest Rate", "c_rate"); kpi("KPI Bad Rate (18m)", "c_bad18")
sheets.append(worksheet("Funded by Quarter", "portfolio", cols=[TQ("Issue Quarter")], rows=[U("c_funded_m")],
                        title="Loan volume by issue quarter ($M funded)"))
sheets.append(worksheet("Bad Rate by Quarter", "portfolio", cols=[TQ("Issue Quarter")], rows=[U("c_bad18")], mark="Line",
                        title="Share of loans that went bad within 18 months, by issue quarter (shown once observable)"))
sheets.append(worksheet("Volume by Grade", "portfolio", rows=[N("Grade")], cols=[U("c_funded_m")], label=True,
                        title="Funded volume by grade ($M)"))
sheets.append(worksheet("Rate vs Risk by Grade", "portfolio", rows=[N("Grade")], cols=[U("c_rate"), U("c_life")], label=True,
                        title="Avg interest rate (all loans) vs lifetime bad rate (matured loans), by grade"))
# Page 2: segments
def seg(name, src, dim, title, order=None, alpha=False, drop_unknown=False):
    srt = [] if alpha else ([sort_by(N(dim), MN(order), "ASC")] if order else [sort_by(N(dim), U("c_bad18"), "DESC")])
    flt = [exclude_filter(dim, "Unknown")] if drop_unknown else []
    sheets.append(worksheet(name, src, rows=[N(dim)], cols=[U("c_bad18")], label=True, sorts=srt, filters=flt, title=title))
seg("Bad Rate by Grade", "portfolio", "Grade", "By grade", alpha=True)
seg("Bad Rate by Purpose", "portfolio", "Purpose", "By loan purpose")
seg("Bad Rate by Term", "portfolio", "Term", "By term")
seg("Bad Rate by DTI", "borrower", "DTI Band", "By debt-to-income (DTI)", "DTI Band Order", drop_unknown=True)
seg("Bad Rate by FICO", "borrower", "FICO Band", "By FICO score", "FICO Band Order")
seg("Bad Rate by Income", "borrower", "Income Band", "By annual income", "Income Band Order", drop_unknown=True)
# Page 3: vintage
sheets.append(worksheet("Vintage Curves", "vintage_curves", cols=[QC("Months on Book")], rows=[U("c_cum")], mark="Line",
                        color=O("Vintage Year"),
                        filters=[eq_filter("Year Point Complete", 1, "vintage_curves"), range_filter("Vintage Year", 2010, 2017)],
                        title="Cumulative bad rate by months on book, one line per vintage year (2010-2017)"))
sheets.append(worksheet("Bad Rate at 12 Months by Vintage", "vintage_curves", cols=[N("Vintage")], rows=[U("c_cum")], label=False,
                        filters=[eq_filter("Months on Book", 12, "vintage_curves"), range_filter("Vintage Year", 2010, 2017)],
                        title="Bad rate at 12 months on book, by issue quarter: same age, fair comparison"))
# Page 4: geography
sheets.append(worksheet("Bad Rate by State", "portfolio", rows=[N("State Name")], cols=[U("c_bad18")],
                        sorts=[sort_by(N("State Name"), U("c_bad18"), "DESC")], label=True,
                        title="Bad rate within 18 months by state (monitoring only, not a lending criterion)"))
sheets.append(worksheet("Bad Rate by Region", "portfolio", rows=[N("Region")], cols=[U("c_bad18"), U("c_funded_m")], label=True,
                        title="By US census region"))
# Page 5: scenarios
sheets.append(worksheet("Policy Back-test", "policy_scenarios", rows=[N("Lens"), N("Rule")],
                        cols=[S("Losses Avoided $M"), S("Interest Forgone $M"), S("Net Impact $M")], label=True,
                        header_widths=[(N("Lens"), 150), (N("Rule"), 330)],
                        sorts=[sort_by(N("Rule"), S("Net Impact $M"), "DESC")],
                        title="Back-test of lending-rule changes on real outcomes ($M)"))
sheets.append(worksheet("Return by Grade", "portfolio", rows=[N("Grade")], cols=[U("c_yield")], label=True,
                        title="Risk-adjusted return over full life by grade (matured loans)"))

# ------------------------------------------------------------------ dashboards
_zid = [100]
HH = [H]   # height of the dashboard currently being built
def z(px, py, pw, ph):
    h = HH[0]
    return f"h='{round(ph*100000/h)}' w='{round(pw*100000/W)}' x='{round(px*100000/W)}' y='{round(py*100000/h)}'"
def nid(): _zid[0] += 1; return _zid[0]
def zsheet(name, *box): return f"<zone {z(*box)} id='{nid()}' is-floating='true' name={qa(name)}><zone-style><format attr='border-style' value='none' /></zone-style></zone>"
def ztext(txt, *box, size=11, bold=False, color="#333333"):
    runs = "".join(f"<run bold='{str(bold).lower()}' fontcolor='{color}' fontsize='{size}'>{escape(line)}</run><run>Æ&#10;</run>" for line in txt.split("\n"))
    return f"<zone {z(*box)} id='{nid()}' is-floating='true' type-v2='text'><formatted-text>{runs}</formatted-text></zone>"
def zlegend(sheet, field, *box):
    return f"<zone {z(*box)} id='{nid()}' is-floating='true' name={qa(sheet)} pane-specification-id='0' param='{field}' type-v2='color' />"
def zparam(p, *box): return f"<zone {z(*box)} id='{nid()}' is-floating='true' mode='compact' param='{p}' type-v2='paramctrl' />"

def dashboard(name, title, subtitle, items, params=(P_YEAR, P_GRADE, P_TERM)):
    h = HH[0]
    zs = [ztext(title, 20, 10, 1000, 36, size=20, bold=True, color="#1F3B57"),
          ztext(subtitle, 20, 46, 1360, 30, size=10, color="#555555")]
    for i, p in enumerate(params): zs.append(zparam(p, 1385 - (len(params) - i) * 165, 8, 160, 50))
    zs += items
    zs.append(ztext("Data: Lending Club accepted loans 2007-2018 (Kaggle), snapshot Mar-2019. 'Bad' = Charged Off or Default. "
                    "Built by Nisarg Patel - SQL in DuckDB, github.com/Nishu1717", 20, h - 25, 1360, 22, size=8, color="#888888"))
    return f"""    <dashboard name={qa(name)}>
      <style />
      <size maxheight='{h}' maxwidth='{W}' minheight='{h}' minwidth='{W}' sizing-mode='fixed' />
      <zones>
        <zone h='100000' id='{nid()}' type-v2='layout-basic' w='100000' x='0' y='0' />
        {chr(10).join('        '+x for x in zs)}
      </zones>
      <simple-id uuid='{{{name_uuid(name)}}}' />
    </dashboard>"""

kw = 220
def at_height(hh, make):
    HH[0] = hh
    d = make()
    HH[0] = H
    return d
dashes = [
 dashboard("1. Portfolio Overview", "Lending Club Portfolio Overview, 2007-2018",
   "2.26M loans, $34.0B funded. Use the filters (top right) to slice by vintage year, grade and term.",
   [zsheet(n, 20 + i*(kw+6), 80, kw, 105) for i, n in enumerate(["KPI Loans (thousands)","KPI Funded","KPI Interest Received",
                                                              "KPI Net Credit Loss","KPI Avg Interest Rate","KPI Bad Rate (18m)"])] +
   [zsheet("Funded by Quarter", 20, 190, 680, 330), zsheet("Bad Rate by Quarter", 710, 190, 670, 330),
    zsheet("Volume by Grade", 20, 530, 560, 335), zsheet("Rate vs Risk by Grade", 590, 530, 790, 335)]),
 dashboard("2. Credit Risk by Segment", "Which segments go bad?",
   "Share of loans that went bad within 18 months of issue (only vintages old enough to measure).",
   [zsheet("Bad Rate by Grade", 20, 85, 440, 380), zsheet("Bad Rate by DTI", 20, 480, 440, 385),
    zsheet("Bad Rate by Purpose", 470, 85, 450, 780),
    zsheet("Bad Rate by Term", 930, 85, 450, 190), zsheet("Bad Rate by FICO", 930, 285, 450, 280),
    zsheet("Bad Rate by Income", 930, 575, 450, 290)]),
 dashboard("3. Vintage Curves", "Did recent vintages really get worse?",
   "Yes. At the same age, 2015-2016 vintages went bad faster than 2012-2014. 18-month bad rate: 7.86% (2013) vs 10.81% (2016).",
   [zsheet("Vintage Curves", 20, 85, 1220, 450),
    zlegend("Vintage Curves", F("vintage_curves", O("Vintage Year")[1]), 1250, 100, 130, 300),
    zsheet("Bad Rate at 12 Months by Vintage", 20, 545, 1360, 320)],
   params=(P_GRADE, P_TERM)),
 at_height(1300, lambda: dashboard("4. Geography", "Where are the loans and the defaults?",
   "For monitoring only. Location is not used in any recommendation, because it can act as a proxy for protected groups (redlining risk).",
   [zsheet("Bad Rate by State", 20, 85, 860, 1180), zsheet("Bad Rate by Region", 890, 85, 490, 300),
    ztext("Fair-lending note\nThe recommended rules use only grade, FICO and DTI.\nThe decline rule hits every region at 0.87x-1.09x\nthe portfolio rate (2016 vintage). A full disparate-impact\ntest on demographic data is still required before launch.",
          890, 400, 490, 200, size=10, color="#444444")])),
 dashboard("5. Policy Scenarios", "What should change?",
   "Blanket declines cut defaults but give up more interest than they save. Recommended: re-price grades, price DTI, and decline one narrow pocket.",
   [zsheet("Policy Back-test", 20, 85, 1360, 470), zsheet("Return by Grade", 20, 565, 640, 300),
    ztext("Recommendations\n1. Re-price grades quarterly from vintage curves (12-month bad-rate trigger).\n   Excess 18-month losses in the 2016 vintage: $153.0M.\n"
          "2. Add a DTI price add-on for DTI 30-40% in grades C-G; cap DTI at 40%.\n   Estimated lifetime earnings shortfall closed: $18.4M.\n"
          "3. Decline grades E-G when FICO < 680 and DTI >= 20%.\n   2016: 2.6% of loans, 39.8% went bad, earned 1.71% vs 7.54%.",
          680, 575, 700, 290, size=11, color="#1F3B57")], params=()),
]

# ------------------------------------------------------------------ assemble
ws_names = [s.split("name=")[1].split(">")[0] for s in sheets]
ZOOM = {n: "entire-view" for n in ws_names if n.startswith("'KPI")}
ZOOM.update({"'Bad Rate by Purpose'": "fit-height", "'Bad Rate by State'": "fit-height"})
def vps(d):
    inside = [n for n in ws_names if f"name={n}" in d]
    return "".join(f"<viewpoint name={n}><zoom type='{ZOOM[n]}' /></viewpoint>" for n in inside if n in ZOOM)
windows = "\n".join([f"    <window class='dashboard' maximized='true' name={qa(d.split('name=')[1].split('>')[0][1:-1])}><viewpoints>{vps(d)}</viewpoints><active id='-1' /></window>" for d in dashes] +
                    [f"    <window class='worksheet' hidden='true' name={n}><cards><edge name='left'><strip size='160'><card type='pages' /><card type='filters' /><card type='marks' /></strip></edge></cards></window>" for n in ws_names])
xml = f"""<?xml version='1.0' encoding='utf-8' ?>
<workbook original-version='18.1' source-build='2025.3.0' source-platform='mac' version='18.1' xmlns:user='http://www.tableausoftware.com/xml/user'>
  <document-format-change-manifest><SheetIdentifierTracking /><WindowsPersistSimpleIdentifiers /></document-format-change-manifest>
  <preferences><preference name='ui.encoding.shelf.height' value='24' /><preference name='ui.shelf.height' value='26' /></preferences>
  <datasources>
{PARAMS}
{chr(10).join(datasource_xml(s) for s in SOURCES)}
  </datasources>
  <worksheets>
{chr(10).join(sheets)}
  </worksheets>
  <dashboards>
{chr(10).join(dashes)}
  </dashboards>
  <windows source-height='30'>
{windows}
  </windows>
</workbook>
"""
xml = xml.replace("<run>Æ&#10;</run>", "<run>Æ&#10;</run>")
if not PACKAGED:
    OUT.write_text(xml, encoding="utf-8")
    print("wrote", OUT, len(xml), "bytes;", len(sheets), "sheets;", len(dashes), "dashboards")
else:
    import zipfile, tempfile
    twbx = OUT.with_suffix(".twbx")
    with tempfile.TemporaryDirectory() as tmp:
        with zipfile.ZipFile(twbx, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("lending_club_portfolio.twb", xml)
            for src in SOURCES:
                h = pathlib.Path(tmp) / f"{src}.hyper"
                n = build_hyper(src, ROOT / "marts" / f"{src}.csv", h)
                z.write(h, f"Data/Extracts/{src}.hyper")
                print(f"  extract {src}: {n} rows")
    print("wrote", twbx, twbx.stat().st_size, "bytes;", len(sheets), "sheets;", len(dashes), "dashboards")
