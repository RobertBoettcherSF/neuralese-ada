#!/usr/bin/env python3
"""Render docs/DESIGN.md to docs/index.html, docs/THESIS.md to
docs/thesis.html and docs/PAPERS.md to docs/papers.html, all with the
same D-005 stamp.

Stamp: v<VERSION> bYYYYMMDD-HHMM <short-sha> (Europe/Berlin), '+' if the
tree is dirty. The same string goes to docs/version.txt.
Needs the Python 'markdown' package (bot-side tool; not part of make test).
Run from a clean tree after committing the sources: python3 tools/build-docs.py
"""
import datetime, html, pathlib, subprocess, sys
from zoneinfo import ZoneInfo

try:
    import markdown
except ImportError:
    sys.exit("build-docs: the Python 'markdown' package is missing "
             "(pip install markdown, or apt install python3-markdown)")

root = pathlib.Path(__file__).resolve().parent.parent
docs = root / "docs"
version = (root / "VERSION").read_text().strip()
sha = subprocess.run(["git", "rev-parse", "--short=7", "HEAD"], cwd=root,
                     check=True, capture_output=True, text=True).stdout.strip()
dirty = subprocess.run(["git", "status", "--porcelain", "--", ".",
                        ":!docs/index.html", ":!docs/thesis.html", ":!docs/papers.html",
                        ":!docs/version.txt"], cwd=root,
                       check=True, capture_output=True, text=True).stdout.strip()
now = datetime.datetime.now(ZoneInfo("Europe/Berlin"))
stamp = f"v{version} b{now:%Y%m%d-%H%M} {sha}{'+' if dirty else ''}"

# Pages serves .md files as plain text, so link the rendered copies.
LINKS = {'href="THESIS.md"': 'href="thesis.html"',
         'href="DESIGN.md"': 'href="index.html"',
         'href="PAPERS.md"': 'href="papers.html"'}
css = """body{font-family:-apple-system,system-ui,sans-serif;max-width:46rem;margin:0 auto;padding:1rem;line-height:1.5;font-size:16px;color:#222}
h1{font-size:1.5rem}h2{font-size:1.2rem;margin-top:1.6rem;border-bottom:1px solid #ddd}
table{border-collapse:collapse;font-size:.82rem;display:block;overflow-x:auto}
th,td{border:1px solid #ccc;padding:.3rem .4rem;vertical-align:top}th{background:#f3f3f3}
code{background:#f5f5f5;padding:0 .2rem;border-radius:3px;font-size:.9em}a{color:#0645ad}
.stamp{font:12px ui-monospace,monospace;color:#666;margin-top:2rem;border-top:1px solid #ddd;padding-top:.5rem}
@media (prefers-color-scheme:dark){body{background:#111;color:#ddd}th{background:#222}code{background:#222}a{color:#8ab4f8}}"""


def render(src, dst, title):
    body = markdown.markdown((docs / src).read_text(), extensions=["tables"])
    for old, new in LINKS.items():
        body = body.replace(old, new)
    page = (f'<!doctype html><html lang="en-GB"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1">'
            f'<title>{title}</title><style>{css}</style></head><body>'
            f'{body}<p class="stamp" id="stamp">{html.escape(stamp)}</p></body></html>\n')
    (docs / dst).write_text(page)


render("DESIGN.md", "index.html", "neuralese-ada design")
render("THESIS.md", "thesis.html", "neuralese-ada thesis")
render("PAPERS.md", "papers.html", "neuralese-ada papers")
(docs / "version.txt").write_text(stamp + "\n")
print(stamp)
