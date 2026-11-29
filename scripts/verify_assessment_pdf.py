"""Check the built PDF against the Markdown source of truth.

Confirms page geometry, embedded fonts, and that every alphanumeric token in the
Markdown answer also appears in the rendered PDF text.
"""

import os
import re
import sys

from pypdf import PdfReader
import pdfplumber

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MD = os.path.join(ROOT, "output_documents",
                  "Development_Platform_Lead_Assessment_Response.md")
PDF = os.path.join(ROOT, "output_documents",
                   "Development_Platform_Lead_Assessment_Response.pdf")

TOKEN = re.compile(r"[A-Za-z0-9]+(?:[./:%\-][A-Za-z0-9]+)*")


def tokens(text):
    out = []
    for m in TOKEN.findall(text):
        m = m.strip("./:%-")
        if m:
            out.append(m)
    return out


def main():
    reader = PdfReader(PDF)
    page = reader.pages[0]
    box = page.mediabox
    width_mm = float(box.width) * 25.4 / 72
    height_mm = float(box.height) * 25.4 / 72
    fonts = set()
    for res in page["/Resources"]["/Font"].get_object().values():
        obj = res.get_object()
        name = str(obj.get("/BaseFont", ""))
        fonts.add(name)
    meta = reader.metadata or {}

    with pdfplumber.open(PDF) as pdf:
        rendered = " ".join(p.extract_text() or "" for p in pdf.pages)

    with open(MD, encoding="utf-8") as fh:
        md_raw = fh.read()
    # Drop markdown heading markers, rules and emphasis markers.
    md_clean = re.sub(r"^#+" , "", md_raw, flags=re.M)
    md_clean = md_clean.replace("|", " ").replace("*", " ").replace("_", " ")
    md_clean = re.sub(r"^---$", " ", md_clean, flags=re.M)

    pdf_tokens = set(t.lower() for t in tokens(rendered))
    md_tokens = tokens(md_clean)
    missing = []
    seen = set()
    for t in md_tokens:
        key = t.lower()
        if key not in pdf_tokens and key not in seen:
            missing.append(t)
            seen.add(key)

    print(f"pdf size       : {width_mm:.1f} x {height_mm:.1f} mm "
          f"({'A4' if abs(width_mm - 210) < 1 and abs(height_mm - 297) < 1 else 'not A4'})")
    print(f"pages          : {len(reader.pages)}")
    print(f"title          : {meta.get('/Title')}")
    print(f"author         : {meta.get('/Author')}")
    print(f"embedded fonts : {len(fonts)}")
    for f in sorted(fonts):
        print(f"                   - {f}")
    print(f"md words       : {len(md_tokens)}")
    print(f"pdf words      : {len(tokens(rendered))}")
    print(f"missing tokens : {len(missing)}")
    if missing:
        print("                   " + ", ".join(missing[:40]))
    ok = len(reader.pages) == 1 and not missing
    print(f"result         : {'PASS - content matches source' if ok else 'CHECK'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
