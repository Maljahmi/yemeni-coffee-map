# PDFs of the codebook and methodology: pandoc to LaTeX (xelatex), Yemeni flag palette
# Run from the project root: python scripts/make_doc_pdfs.py
import pathlib, subprocess, datetime, re, shutil, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA, TPL = ROOT / "data", ROOT / "scripts" / "pdf"
TMP = pathlib.Path(tempfile.gettempdir()) / "doc-pdfs"
TMP.mkdir(parents=True, exist_ok=True)
PANDOC = shutil.which("pandoc") or "D:/Apps/Pandoc/pandoc.exe"

# table column widths: separator dashes in proportion to the longest cell
def widths(m):
    rows = m.group(1).splitlines()
    cells = [[c.strip() for c in r.strip("|").split("|")] for r in rows]
    if len(cells) < 2 or not re.fullmatch(r"[-: |]+", rows[1]):
        return m.group(1)
    body = [r for i, r in enumerate(cells) if i != 1]
    w = [max(6, min(60, max(len(r[j]) for r in body if j < len(r)))) for j in range(len(cells[1]))]
    rows[1] = "|" + "|".join("-" * x for x in w) + "|"
    return "\n".join(rows) + "\n"

def build(name, title, kicker, subtitle):
    md = (DATA / f"{name}.md").read_text(encoding="utf-8")
    md = re.sub(r"\A# .*\n+", "", md)  # cover carries the title
    md = re.sub(r"((?:^\|.*\|\n)+)", widths, md, flags=re.M)
    src = TMP / f"{name}.md"; src.write_text(md, encoding="utf-8")
    d = datetime.date.today()
    defs = TMP / f"{name}-defs.tex"
    tex = r"\newcommand{\doctitle}{%s}\newcommand{\dockicker}{%s}\newcommand{\docsubtitle}{%s}\newcommand{\docdate}{%s}"
    defs.write_text(tex % (title, kicker, subtitle, f"{d:%B} {d.day}, {d.year}") + "\n", encoding="utf-8")
    out = DATA / f"yemeni-coffee-{name.lower()}.pdf"
    subprocess.run([PANDOC, str(src), "-f", "markdown-smart", "--columns=40", "-o", str(out), "--pdf-engine=xelatex",
                    "-H", str(defs), "-H", str(TPL / "header.tex"), "-B", str(TPL / "cover.tex"),
                    "-V", "geometry:margin=1in", "-V", "geometry:headheight=14pt", "-V", "fontsize=11pt",
                    "-V", "colorlinks=true", "-V", "linkcolor=ycred", "-V", "urlcolor=ycred",
                    "-V", "papersize=letter"], check=True, cwd=TMP)
    print("Wrote", out, out.stat().st_size, "bytes")

build("CODEBOOK", "Codebook", "Dataset documentation", "U.S. Yemeni coffee venues: every column, its values and how it is filled")
build("METHODOLOGY", "How the Dataset Was Made", "Methodology statement", "Sources, rules and checks behind the U.S. Yemeni coffee venue list")
