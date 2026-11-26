"""Builds Olives_Interview_Prep.pdf from Olives_Interview_Prep.md.

How it works:
  1. Markdown -> HTML with the `markdown` package (pip install markdown).
  2. The two ASCII diagrams (marked with <!-- diagram:NAME -->) are replaced by drawn SVG diagrams.
  3. Chrome / Edge in headless mode prints the HTML page to PDF (no extra PDF library needed).

Run from anywhere:  python docs/build_pdf.py
"""
import pathlib
import re
import shutil
import subprocess
import sys

import markdown

HERE = pathlib.Path(__file__).resolve().parent
SRC = HERE / "Olives_Interview_Prep.md"
HTML = HERE / "Olives_Interview_Prep.html"
PDF = HERE / "Olives_Interview_Prep.pdf"

# ---------------------------------------------------------------- diagrams (SVG)
OLIVE, INK, MUTED, LINE, SOFT = "#1F4E3D", "#1d2521", "#5b6660", "#9aa8a0", "#eef4f0"


def box(x, y, w, h, title, sub=None, fill=SOFT, stroke=OLIVE, bold=True, size=12):
    t = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{fill}" stroke="{stroke}" stroke-width="1.3"/>'
    cy = y + h / 2 + (-6 if sub else 4)
    t += f'<text x="{x + w / 2}" y="{cy}" text-anchor="middle" font-size="{size}" font-weight="{600 if bold else 400}" fill="{INK}">{title}</text>'
    if sub:
        t += f'<text x="{x + w / 2}" y="{cy + 15}" text-anchor="middle" font-size="10" fill="{MUTED}">{sub}</text>'
    return t


def arrow(x1, y1, x2, y2, label=None, dy=-6):
    t = f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{LINE}" stroke-width="1.6" marker-end="url(#arr)"/>'
    if label:
        t += f'<text x="{(x1 + x2) / 2}" y="{(y1 + y2) / 2 + dy}" text-anchor="middle" font-size="10" fill="{MUTED}">{label}</text>'
    return t


DEFS = (f'<defs><marker id="arr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" '
        f'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{LINE}"/></marker></defs>')


def svg(w, h, body, caption):
    return (f'<figure class="diagram"><svg viewBox="0 0 {w} {h}" width="100%" role="img" '
            f'font-family="Segoe UI, Arial, sans-serif">{DEFS}{body}</svg><figcaption>{caption}</figcaption></figure>')


def flow_diagram():
    b = ""
    # Row 1: planning + loading + delivery
    row1 = [("Pending", "imported"), ("Assigned", "on a trip"), ("Preparing", "warehouse"),
            ("Loaded", "both confirm"), ("Out for delivery", "trip started")]
    x, w, gap = 8, 116, 20
    for i, (t, s) in enumerate(row1):
        b += box(x + i * (w + gap), 40, w, 46, t, s)
        if i:
            b += arrow(x + i * (w + gap) - gap, 63, x + i * (w + gap) - 2, 63)
    roles1 = [("Dispatcher", 0, 1), ("Warehouse + Driver", 2, 3), ("Driver", 4, 4)]
    for name, a, z in roles1:
        x1, x2 = x + a * (w + gap), x + z * (w + gap) + w
        b += f'<line x1="{x1}" y1="24" x2="{x2}" y2="24" stroke="{OLIVE}" stroke-width="3" stroke-linecap="round"/>'
        b += f'<text x="{(x1 + x2) / 2}" y="16" text-anchor="middle" font-size="11" font-weight="600" fill="{OLIVE}">{name}</text>'
    # down to results
    b += arrow(x + 4 * (w + gap) + w / 2, 86, x + 4 * (w + gap) + w / 2, 128)
    # Row 2 (right to left): result -> settling -> closed -> ERP
    b += f'<rect x="484" y="130" width="188" height="78" rx="8" fill="#fff" stroke="{OLIVE}" stroke-width="1.3"/>'
    b += f'<text x="578" y="154" text-anchor="middle" font-size="12" font-weight="600" fill="{INK}">Result per invoice</text>'
    for i, r in enumerate(["Delivered · Partially delivered", "Failed (reason) · Rescheduled (date)"]):
        b += f'<text x="578" y="{175 + i * 15}" text-anchor="middle" font-size="10" fill="{MUTED}">{r}</text>'
    b += arrow(484, 169, 438, 169)
    b += box(312, 146, 124, 46, "Trip Settling", "driver ended trip")
    b += arrow(312, 169, 268, 169)
    b += box(144, 146, 122, 46, "Trip Closed", "difference = 0")
    b += arrow(144, 169, 102, 169)
    b += box(8, 146, 92, 46, "ERP", "results sent", fill="#fff")
    b += f'<text x="374" y="222" text-anchor="middle" font-size="11" font-weight="600" fill="{OLIVE}">Warehouse + Accountant</text>'
    b += f'<text x="54" y="222" text-anchor="middle" font-size="11" font-weight="600" fill="{OLIVE}">Background job</text>'
    b += f'<text x="578" y="226" text-anchor="middle" font-size="10" fill="{MUTED}">GPS check-in · POD · payment</text>'
    return svg(680, 236, b, "The life of one invoice. The bars show who acts at each step.")


def architecture_diagram():
    b = ""
    # Flutter app
    b += f'<rect x="8" y="8" width="208" height="300" rx="10" fill="#fff" stroke="{OLIVE}" stroke-width="1.5"/>'
    b += f'<text x="112" y="30" text-anchor="middle" font-size="13" font-weight="700" fill="{OLIVE}">Flutter app (one for all roles)</text>'
    layers = [("Views", "StatelessWidget only"), ("Providers", "ChangeNotifier = controllers"),
              ("Repositories", "one per API area"), ("ApiClient", "adds JWT, parses errors")]
    for i, (t, s) in enumerate(layers):
        y = 44 + i * 64
        b += box(24, y, 176, 46, t, s)
        if i:
            b += arrow(112, y - 18, 112, y - 2)
    b += f'<text x="112" y="300" text-anchor="middle" font-size="10" fill="{MUTED}">+ OfflineQueue · GpsTracker</text>'
    # API
    b += f'<rect x="440" y="8" width="232" height="232" rx="10" fill="#fff" stroke="{OLIVE}" stroke-width="1.5"/>'
    b += f'<text x="556" y="30" text-anchor="middle" font-size="13" font-weight="700" fill="{OLIVE}">ASP.NET Core 8 Web API</text>'
    api = [("Controllers", "route + [Authorize(Roles)]"), ("Services", "ALL business rules"),
           ("EF Core DbContext", "C# classes ⇄ SQL")]
    for i, (t, s) in enumerate(api):
        y = 44 + i * 64
        b += box(456, y, 200, 46, t, s)
        if i:
            b += arrow(556, y - 18, 556, y - 2)
    # REST arrow
    b += arrow(216, 250, 452, 70)
    b += f'<text x="300" y="150" font-size="11" font-weight="600" fill="{INK}" transform="rotate(-37 300 150)">HTTP + JSON (REST)</text>'
    b += f'<text x="318" y="166" font-size="10" fill="{MUTED}" transform="rotate(-37 318 166)">Authorization: Bearer &lt;JWT&gt;</text>'
    # SQL Server cylinder
    cx, top = 556, 270
    b += (f'<path d="M476,{top} v44 a80,10 0 0 0 160,0 v-44" fill="{SOFT}" stroke="{OLIVE}" stroke-width="1.3"/>'
          f'<ellipse cx="{cx}" cy="{top}" rx="80" ry="10" fill="#fff" stroke="{OLIVE}" stroke-width="1.3"/>'
          f'<text x="{cx}" y="{top + 30}" text-anchor="middle" font-size="12" font-weight="600" fill="{INK}">SQL Server</text>'
          f'<text x="{cx}" y="{top + 44}" text-anchor="middle" font-size="9.5" fill="{MUTED}">HF/DF tables · unique indexes</text>')
    b += arrow(556, 222, 556, 258)
    # ERP side
    b += box(250, 330, 170, 46, "ErpSyncService", "background job · retry · log")
    b += box(250, 268, 170, 46, "IErpClient", "Mock now · real ERP later", fill="#fff")
    b += arrow(456, 131, 422, 280)   # Services → IErpClient
    b += arrow(335, 330, 335, 316)
    b += box(30, 330, 150, 46, "Company ERP", "invoices in · results out", fill="#fff")
    b += arrow(250, 291, 182, 340)
    return svg(680, 386, b, "Architecture. The app never talks to the database; only the API does.")


DIAGRAMS = {"flow": flow_diagram, "architecture": architecture_diagram}

# ---------------------------------------------------------------- page style
CSS = f"""
@page {{ size: A4; margin: 18mm 17mm 18mm 17mm;
  @bottom-center {{ content: "Olives Delivery — Interview Prep   ·   " counter(page); font: 9px 'Segoe UI', Arial; color: #8a958f; }} }}
html {{ -webkit-print-color-adjust: exact; print-color-adjust: exact; }}
body {{ font-family: 'Segoe UI', Arial, sans-serif; font-size: 10.6pt; line-height: 1.5; color: {INK}; }}
h1 {{ font-size: 28pt; color: {OLIVE}; margin: 40px 0 4px; letter-spacing: -0.5px; }}
h1 + p em {{ font-size: 12.5pt; color: {MUTED}; }}
h2 {{ font-size: 17pt; color: {OLIVE}; break-after: avoid; border-bottom: 2px solid {OLIVE}; padding-bottom: 4px; margin: 26px 0 8px; }}
h2:first-of-type {{ break-before: page; margin-top: 0; }}  /* cover + contents on page 1, then content flows */
h3 {{ font-size: 12.5pt; color: {INK}; margin: 20px 0 6px; break-after: avoid; }}
h3 + ul, h3 + p {{ break-before: avoid; }}
p {{ margin: 6px 0; }}
ul, ol {{ margin: 4px 0 8px; padding-left: 22px; }}
li {{ margin: 2px 0; }}
strong {{ color: #0f2a20; }}
hr {{ display: none; }}
code {{ font-family: Consolas, 'Cascadia Mono', monospace; font-size: 9pt; background: #eef1ef; padding: 1px 4px; border-radius: 3px; }}
pre {{ background: #f4f6f5; border: 1px solid #dfe5e1; border-left: 3px solid {OLIVE}; border-radius: 6px; padding: 8px 10px;
  font-size: 8.6pt; line-height: 1.4; white-space: pre-wrap; break-inside: avoid; }}
pre code {{ background: none; padding: 0; font-size: inherit; }}
table {{ border-collapse: collapse; width: 100%; margin: 8px 0 12px; font-size: 9.6pt; break-inside: avoid; }}
th {{ background: {OLIVE}; color: #fff; text-align: left; padding: 5px 8px; font-weight: 600; }}
td {{ padding: 5px 8px; border-bottom: 1px solid #dfe5e1; vertical-align: top; }}
tr:nth-child(even) td {{ background: #f6f8f7; }}
blockquote {{ margin: 10px 0; padding: 8px 14px; background: {SOFT}; border-left: 4px solid {OLIVE}; border-radius: 0 6px 6px 0; break-inside: avoid; }}
blockquote p {{ margin: 3px 0; }}
figure.diagram {{ margin: 10px 0 14px; padding: 10px; border: 1px solid #dfe5e1; border-radius: 8px; break-inside: avoid; }}
figcaption {{ font-size: 9pt; color: {MUTED}; text-align: center; margin-top: 4px; }}
h4 + p, p:has(> strong:first-child) {{ break-inside: avoid; }}
"""


def build_html() -> str:
    text = SRC.read_text(encoding="utf-8")

    # Replace "<!-- diagram:name -->" + the fenced ASCII block after it with the drawn SVG.
    def swap(m):
        return "\n" + DIAGRAMS[m.group(1)]() + "\n"
    text = re.sub(r"<!-- diagram:(\w+) -->\s*```.*?```", swap, text, flags=re.S)

    body = markdown.markdown(text, extensions=["tables", "fenced_code", "sane_lists"])
    # Model-answer questions: keep each question + answer together on one page.
    body = re.sub(r"<p><strong>(★ )?(Q\d+\..*?)</strong>\s*", r'<p class="q"><strong>\1\2</strong><br>', body)
    body = body.replace("★", '<span style="color:#c27c0e">★</span>')
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Olives Interview Prep</title>'
            f'<style>{CSS} p.q {{ break-inside: avoid; margin: 9px 0; }}</style></head><body>{body}</body></html>')


def find_browser() -> str:
    candidates = [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ]
    for c in candidates:
        if pathlib.Path(c).exists():
            return c
    for name in ("chrome", "msedge", "chromium", "google-chrome"):
        if shutil.which(name):
            return shutil.which(name)
    sys.exit("Chrome or Edge not found — open Olives_Interview_Prep.html and use Print → Save as PDF.")


def main():
    HTML.write_text(build_html(), encoding="utf-8")
    browser = find_browser()
    subprocess.run([browser, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                    f"--print-to-pdf={PDF}", HTML.as_uri()], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(f"Wrote {PDF}  ({PDF.stat().st_size // 1024} KB) using {pathlib.Path(browser).name}")


if __name__ == "__main__":
    main()
