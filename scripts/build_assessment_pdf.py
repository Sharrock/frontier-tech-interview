"""Build the Development Platform Lead assessment response as a single-page A4 PDF.

Uses the pdf skill's reportlab path (Platypus flowables) and verifies the result
with pypdf (page count) and pdfplumber (content bounding box / page fill).

Usage:
    python scripts/build_assessment_pdf.py --body-size 9.35 --gap 1.25
    python scripts/build_assessment_pdf.py --sweep   # search for the tightest single-page fit
"""

import argparse
import os
import sys

from reportlab.lib import colors
from reportlab.lib.enums import TA_JUSTIFY, TA_RIGHT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    HRFlowable,
    Paragraph,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)
from pypdf import PdfReader
import pdfplumber

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "output_documents", "Development_Platform_Lead_Assessment_Response.pdf")

# A4 with 10mm top / 9mm bottom / 12mm side margins, matching the print CSS.
MARGIN_TOP = 28.3
MARGIN_BOTTOM = 25.5
MARGIN_SIDE = 34.0
PAGE_W, PAGE_H = A4
FRAME_W = PAGE_W - 2 * MARGIN_SIDE

NAVY = colors.HexColor("#1F3A5F")
INK_DARK = colors.HexColor("#12263A")
INK_WHY = colors.HexColor("#33475B")
RULE = colors.HexColor("#C2CBD6")
ROW_ALT = colors.HexColor("#F5F7FA")
CELL_RULE = colors.HexColor("#CCD4DD")
THESIS_BG = colors.HexColor("#EEF2F7")
GREY = colors.HexColor("#6B7684")
FONT_DIR = r"C:\Windows\Fonts"


def register_fonts():
    mapping = {
        "Calibri": "calibri.ttf",
        "Calibri-Bold": "calibrib.ttf",
        "Calibri-Italic": "calibrii.ttf",
        "Calibri-BoldItalic": "calibrili.ttf",
    }
    for name, filename in mapping.items():
        pdfmetrics.registerFont(TTFont(name, os.path.join(FONT_DIR, filename)))
    pdfmetrics.registerFontFamily(
        "Calibri",
        normal="Calibri",
        bold="Calibri-Bold",
        italic="Calibri-Italic",
        boldItalic="Calibri-BoldItalic",
    )


def styles(body_size, body_leading, gap=1.0):
    out = {
        "title": ParagraphStyle(
            "title", fontName="Calibri-Bold", fontSize=14, leading=15.4,
            textColor=NAVY, spaceAfter=0,
        ),
        "sub": ParagraphStyle(
            "sub", fontName="Calibri", fontSize=7.6, leading=9, textColor=GREY,
        ),
    }
    out["sub_r"] = ParagraphStyle("sub_r", parent=out["sub"], alignment=TA_RIGHT)
    out.update({
        "thesis": ParagraphStyle(
            "thesis", fontName="Calibri-Bold", fontSize=body_size + 0.1,
            leading=body_leading + 0.2, textColor=NAVY, alignment=TA_JUSTIFY,
        ),
        "h2": ParagraphStyle(
            "h2", fontName="Calibri-Bold", fontSize=body_size - 0.5,
            leading=body_size + 1.0, textColor=NAVY,
            spaceBefore=0, spaceAfter=3.4 * gap,
        ),
        "body": ParagraphStyle(
            "body", fontName="Calibri", fontSize=body_size, leading=body_leading,
            alignment=TA_JUSTIFY, spaceAfter=4.3 * gap,
            textColor=colors.HexColor("#1A1A1A"),
        ),
        "cell": ParagraphStyle(
            "cell", fontName="Calibri", fontSize=body_size - 1.0, leading=body_leading - 1.6,
        ),
        "cell_h": ParagraphStyle(
            "cell_h", fontName="Calibri-Bold", fontSize=body_size - 1.3,
            leading=body_leading - 2.0, textColor=colors.white,
        ),
    })
    return out


def heading(text, st, gap=1.0):
    """Navy small heading with a thin rule beneath."""
    return [
        Spacer(1, 4.2 * gap),
        Paragraph(text.upper(), st["h2"]),
        HRFlowable(width="100%", thickness=0.5, color=RULE, spaceAfter=3.6 * gap, spaceBefore=0),
    ]


def thesis_box(text, st):
    table = Table([[Paragraph(text, st["thesis"])]], colWidths=[FRAME_W])
    table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), THESIS_BG),
        ("LINEBEFORE", (0, 0), (0, -1), 2.6, NAVY),
        ("LEFTPADDING", (0, 0), (-1, -1), 7),
        ("RIGHTPADDING", (0, 0), (-1, -1), 7),
        ("TOPPADDING", (0, 0), (-1, -1), 4.5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4.5),
    ]))
    return table


def commitments_table(rows, st):
    data = [[Paragraph("90-day commitment", st["cell_h"]), Paragraph("Measure", st["cell_h"])]]
    for left, right in rows:
        data.append([Paragraph(left, st["cell"]), Paragraph(right, st["cell"])])
    table = Table(data, colWidths=[FRAME_W * 0.57, FRAME_W * 0.43], repeatRows=1)
    table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), NAVY),
        ("BACKGROUND", (0, 2), (-1, 2), ROW_ALT),
        ("BACKGROUND", (0, 4), (-1, 4), ROW_ALT),
        ("LINEBELOW", (0, 1), (-1, -1), 0.5, CELL_RULE),
        ("LEFTPADDING", (0, 0), (-1, -1), 5),
        ("RIGHTPADDING", (0, 0), (-1, -1), 5),
        ("TOPPADDING", (0, 0), (-1, -1), 2.9),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 2.9),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ]))
    return table


def footer(canvas, _doc):
    canvas.saveState()
    y = MARGIN_BOTTOM - 11
    canvas.setStrokeColor(RULE)
    canvas.setLineWidth(0.5)
    canvas.line(MARGIN_SIDE, y + 8, PAGE_W - MARGIN_SIDE, y + 8)
    canvas.setFont("Calibri", 6.9)
    canvas.setFillColor(GREY)
    canvas.drawString(MARGIN_SIDE, y, "Development Platform Lead \u00b7 candidate submission")
    canvas.drawRightString(PAGE_W - MARGIN_SIDE, y, "One page, as briefed")
    canvas.restoreState()


THESIS = (
    "Theme: move the team from a reactive queue to a product with a roadmap, "
    "defined offerings and adoption targets."
)

FIRST_MONTH = (
    "Three engineers support ~150 developers (1:50). Every complaint is the same root cause "
    "from a different angle: the team absorbs demand reactively rather than shipping a product. "
    "Variability multiplies support cost (\u201ceveryone works differently\u201d); bespoke support for "
    "bespoke teams earns \u201cthey don\u2019t understand our product\u201d; a queue with no roadmap produces "
    "\u201cno time for ideas\u201d; shipping without designing adoption produces \u201csome teams still use the "
    "old approach.\u201d At 1:50 coverage the only sustainable model is self-service, standard golden "
    "paths, automation and AI leverage \u2014 not more effort. "
    "<b><font color='#12263A'>So I change how the team works before adding to what it works on.</font></b>"
)

MOVES = [
    (
        "1. Convert the queue into a product (weeks 1\u20134).",
        " Single intake for all platform demand; a standing forum with development leads and a "
        "Principal Engineer as representative customers; a published catalogue of what the team owns "
        "and does not own; a quarterly roadmap that dev leaders help rank. ",
        "Why:",
        " \u201cthey don\u2019t understand our requirements\u201d is fixed by continuous customer discovery, and "
        "\u201cno time to implement\u201d is a capacity-allocation problem \u2014 solved by explicit allocation "
        "(~50% roadmap / 30% committed demand / 20% toil reduction), not extra effort. A rotating "
        "\u201crunner\u201d absorbs interruptions so the others keep shipping.",
    ),
    (
        "2. Treat recurring support as product defects.",
        " Rank the top ten recurring request types by hours consumed; fund a fix for each with an "
        "owner and a target that \u201cthis class of request no longer reaches us\u201d via self-service "
        "runbook, pipeline guardrail or automated remediation. ",
        "Why:",
        " removing the largest toil sources buys back the capacity that funds everything else.",
    ),
    (
        "3. Golden paths instead of bespoke infrastructure.",
        " Ship opinionated self-service assets: Terraform/Bicep modules for standard dev/test "
        "topologies, an AKS application baseline, reusable pipeline templates (Azure DevOps, GitHub "
        "Actions where it fits), environment templates, OpenTelemetry/Prometheus/Grafana "
        "observability by default, policy-as-code guardrails. One supported path per common "
        "archetype plus a real exception route. ",
        "Why:",
        " three engineers cannot hold 150 developers\u2019 unique choices; the answer to variability is "
        "not a mandate but making the standard path the fastest and cheapest option.",
    ),
    (
        "4. Make adoption the deliverable.",
        " Each improvement ships with a named product-team co-owner, funded migration work (we "
        "migrate <i>with</i> teams, not at them), a champion per team, and a sunset date for the "
        "superseded approach. Segment teams: go deep with high-traction teams; co-design an archetype "
        "with teams whose products genuinely have unusual requirements; stop subsidising laggards "
        "rather than forcing them. ",
        "Why:",
        " previous improvements stalled because shipping counted as done. Adoption needs an owner, a "
        "budget and a deadline \u2014 and I will not run big-bang migrations that risk release commitments.",
    ),
    (
        "5. Multiply the team with AI, and contain the risk it adds.",
        " Use Copilot/agents to generate IaC and pipeline boilerplate from golden-path templates, "
        "summarise build and deployment failures, and draft answers to common requests from our "
        "documentation. Because this raises change volume, pair it with automated guardrails \u2014 "
        "policy-as-code, required review, pipeline security and compliance gates. ",
        "Why:",
        " this is the realistic way a three-person team closes a service gap without headcount, "
        "provided safety checks are automated rather than manual.",
    ),
    (
        "6. Prove value in numbers.",
        " Report DORA metrics plus toil hours per team, lead time to obtain an environment, "
        "golden-path adoption rate and cost per non-prod environment; run a cost pass (rightsizing, "
        "non-prod scheduling, licence/SKU rationalisation) with recommendations to you. ",
        "Why:",
        " \u201cmore value from tooling\u201d is answered with evidence, and a baseline is how I show "
        "progress below.",
    ),
]

COMMITMENTS = [
    ("Roadmap, catalogue and intake live; allocation in effect",
     "Queue ceiling held; runner rotation working"),
    ("Top 5 recurring support causes removed or self-served",
     "Their support hours trending to near zero"),
    ("One golden path used end-to-end by two pilot teams",
     "Environment lead time and change-failure rate for pilots"),
    ("Two more improvements in migration with co-owners and sunset dates",
     "Teams live; old approach disabled for early cohorts"),
]

LEADING = (
    "Keep priorities few and visible; protect roadmap engineers from ad-hoc demand; use one-on-ones "
    "to widen skills (cloud/IaC, pipelines, observability, security) so no capability sits with one "
    "person; require runbooks over heroics, including for Manila. I will report progress, missed "
    "commitments and revised dates plainly \u2014 a roadmap I can defend beats an ambitious one I cannot."
)

ASSUMPTIONS = (
    "Three FTE is fixed for now, so the plan relies on leverage not hiring; Azure primary with AWS "
    "retained, Azure DevOps as main pipeline platform; no authority to mandate tooling on teams that "
    "don\u2019t report to me, so service quality, influence and sunset dates are my levers; budget "
    "approval and release coordination/approval sit outside me; legacy products with immovable stacks "
    "need long-lived supported patterns rather than migration; and you back the allocation and sunset "
    "decisions publicly."
)


def build(body_size, gap=1.0):
    body_leading = round(body_size * 1.30, 2)
    st = styles(body_size, body_leading, gap)
    story = []

    story.append(Paragraph("Development Platform Lead \u2014 Assessment Response", st["title"]))
    story.append(Spacer(1, 2.2))
    creds = Table(
        [[Paragraph("Offline candidate assessment", st["sub"]),
          Paragraph("Platform capability \u00b7 DevOps team \u00b7 non-production environments", st["sub_r"])]],
        colWidths=[FRAME_W * 0.45, FRAME_W * 0.55],
    )
    creds.setStyle(TableStyle([
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 0),
        ("TOPPADDING", (0, 0), (-1, -1), 0),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 0),
    ]))
    story.append(creds)
    story.append(Spacer(1, 3.2))
    story.append(HRFlowable(width="100%", thickness=1.6, color=NAVY, spaceAfter=6.5))

    story.append(thesis_box(THESIS, st))
    story.append(Spacer(1, 2.0))

    story += heading("What the first month told me", st, gap)
    story.append(Paragraph(FIRST_MONTH, st["body"]))

    story += heading("Approach, and why", st, gap)
    for lead, mid, why, why_text in MOVES:
        text = (
            f"<b><font color='#12263A'>{lead}</font></b>{mid}"
            f"<i><font color='#33475B'>{why}</font></i>{why_text}"
        )
        story.append(Paragraph(text, st["body"]))

    story.append(Spacer(1, 1.0 * gap))
    story.append(commitments_table(COMMITMENTS, st))

    story += heading("Leading the team through it", st, gap)
    story.append(Paragraph(LEADING, st["body"]))

    story += heading("Assumptions", st, gap)
    story.append(Paragraph(ASSUMPTIONS, st["body"]))

    doc = SimpleDocTemplate(
        OUT,
        pagesize=A4,
        leftMargin=MARGIN_SIDE,
        rightMargin=MARGIN_SIDE,
        topMargin=MARGIN_TOP,
        bottomMargin=MARGIN_BOTTOM,
        title="Development Platform Lead \u2014 Assessment Response",
        author="Candidate submission",
        subject="Offline candidate assessment",
    )
    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return body_leading


def measure():
    """Read back the built PDF and report how the content actually fitted."""
    reader = PdfReader(OUT)
    pages = len(reader.pages)
    with pdfplumber.open(OUT) as pdf:
        page = pdf.pages[0]
        # Footer is drawn at 6.9pt; the smallest body/table style is larger than 7.2pt,
        # so font size separates the footer from the flowed content.
        body_chars = [c for c in page.chars if c["text"].strip() and float(c["size"]) >= 7.2]
        footer_present = any(float(c["size"]) < 7.2 for c in page.chars)
        body_words = page.crop((0, 0, PAGE_W, PAGE_H - MARGIN_BOTTOM)).extract_text() or ""
        top = min(c["top"] for c in body_chars)
        bottom = max(c["bottom"] for c in body_chars)
        lines = len({round(c["top"], 1) for c in body_chars})
        ink_words = len(body_words.split())
    usable = PAGE_H - MARGIN_TOP - MARGIN_BOTTOM
    used = bottom - MARGIN_TOP
    return {
        "pages": pages,
        "usable": usable,
        "used": used,
        "fill": 100 * used / usable,
        "top": top,
        "bottom": bottom,
        "lines": lines,
        "words": ink_words,
        "footer": footer_present,
    }


def report(body_size, body_leading, gap, m):
    print(f"body font      : {body_size}pt / {body_leading}pt leading (spacing x{gap:.2f})")
    print(f"pages          : {m['pages']}")
    print(f"usable height  : {m['usable']:.1f}pt")
    print(f"body extent    : {m['top']:.1f}pt to {m['bottom']:.1f}pt from page top "
          f"({m['used']:.1f}pt used)")
    print(f"frame floor    : {PAGE_H - MARGIN_BOTTOM:.1f}pt")
    print(f"page fill      : {m['fill']:.1f}%")
    print(f"text lines     : {m['lines']}")
    print(f"words rendered : {m['words']}")
    print(f"footer drawn   : {m['footer']}")
    ok = (m["pages"] == 1 and m["used"] <= m["usable"] and m["footer"] and m["words"] >= 800)
    print(f"result         : {'PASS - single page, all content present' if ok else 'FAIL'}")
    return ok


def sweep(candidates):
    """Find the largest type/spacing that still fits one page, closest to full."""
    best = None
    for body_size, gap in candidates:
        leading = build(body_size, gap)
        m = measure()
        fits = m["pages"] == 1 and m["used"] <= m["usable"] and m["words"] >= 800
        print(f"sweep {body_size:>4.2f}pt x{gap:.2f} -> {m['fill']:>5.1f}% fill, "
              f"{m['pages']} page(s), {m['words']} words {'(fits)' if fits else '(overflow)'}")
        if fits and (best is None or m["fill"] > best[1]):
            best = (body_size, m["fill"], leading, gap)
    if best is None:
        print("no candidate fits")
        return False
    body_size, _, leading, gap = best
    print(f"\nbest fit       : {body_size}pt, spacing x{gap:.2f}")
    return report(body_size, leading, gap, build_and_measure(body_size, gap, leading))


def build_and_measure(body_size, gap, leading):
    build(body_size, gap)
    return measure()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--body-size", type=float, default=9.1)
    parser.add_argument("--gap", type=float, default=1.0)
    parser.add_argument("--sweep", action="store_true",
                        help="try a range of sizes/spacings and keep the best single-page fit")
    args = parser.parse_args()
    register_fonts()
    if args.sweep:
        candidates = [(round(8.9 + 0.15 * i, 2), g) for i in range(7) for g in (1.0, 1.25, 1.5)]
        ok = sweep(candidates)
    else:
        leading = build(args.body_size, args.gap)
        ok = report(args.body_size, leading, args.gap, measure())
    sys.exit(0 if ok else 1)
