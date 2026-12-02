#!/usr/bin/env python3
"""Turn the EP inspection report Word template into the app's fill-in master.

  python3 tool/make_template.py templates/EP_Inspection_report_template2.docx assets/report_template.docx

Keeps all styles, header/footer, logos, page setup and table formatting. Changes:
  * yellow-highlighted example text -> {{placeholders}} filled by the app
  * fixes: "Tracability" -> "Traceability", "N° de réference" -> "N° de référence",
    consistent "Label :" formatting, safety rules get their own bold label
  * adds Location and Participants rows to the traceability table
  * the observation example (heading + image + caption) -> {{OBSERVATIONS}} block,
    generated per section by the app; the example image is removed
  * Actions table: header row bold + shaded + repeats on each page; one template row
  * guidance comments removed (their advice is shown as hints in the app)
Paragraphs/rows are located by their w14:paraId, so this is independent of how
Word split the text into runs.
"""
import re
import sys
import zipfile

SRC, DST = sys.argv[1], sys.argv[2]

zin = zipfile.ZipFile(SRC)
files = {n: zin.read(n) for n in zin.namelist()}
doc = files["word/document.xml"].decode("utf-8")

BI = "<w:b/><w:bCs/><w:i/>"


def run(text, rpr=""):
    return f'<w:r>{"<w:rPr>" + rpr + "</w:rPr>" if rpr else ""}<w:t xml:space="preserve">{text}</w:t></w:r>'


def para_re(pid):
    return re.compile(r'<w:p [^>]*w14:paraId="%s"[^>]*?(?:/>|>.*?</w:p>)' % pid, re.S)


def get_para(pid):
    m = para_re(pid).search(doc)
    assert m, f"paragraph {pid} not found"
    return m


def set_runs(pid, runs_xml):
    """Keep the paragraph's <w:p> tag and <w:pPr>, replace everything else."""
    global doc
    m = get_para(pid)
    p = m.group(0)
    open_tag = re.match(r"<w:p [^>]*>", p).group(0)
    ppr = re.search(r"<w:pPr>.*?</w:pPr>", p, re.S)
    new = open_tag + (ppr.group(0) if ppr else "") + runs_xml + "</w:p>"
    doc = doc[: m.start()] + new + doc[m.end():]


def replace_paras(pids, new_xml):
    """Replace a contiguous run of paragraphs (first..last) with new_xml."""
    global doc
    first, last = get_para(pids[0]), get_para(pids[-1])
    doc = doc[: first.start()] + new_xml + doc[last.end():]


def row_re(pid):
    return re.compile(r'<w:tr [^>]*w14:paraId="%s"[^>]*>.*?</w:tr>' % pid, re.S)


EN = '<w:lang w:val="en-GB"/>'

# --- Title block -------------------------------------------------------------
set_runs("6BDF433D", run("{{title}}", EN))

# --- Documentation -----------------------------------------------------------
set_runs("21834140", run("Reference documents : ", BI) + run("{{reference_documents}}"))
set_runs("7C59C680", run("Safety rules/codes : ", BI) + run("{{safety_rules}}"))

# --- Traceability ------------------------------------------------------------
set_runs("5CADE14C", run("Traceability"))
FR = '<w:lang w:val="fr-CH"/>'
set_runs("0FB3B2E8", run("N° de référence :", BI + FR) + run(" ", FR) + run("{{reference_number}}", "<w:i/>" + FR))
set_runs("7BE3378F", run("EDMS N° :", BI) + run(" ") + run("{{edms_number}}", "<w:b/><w:bCs/>"))
set_runs("1EDEA674", run("Prepared by :", BI) + run(" {{prepared_by}}"))
set_runs("5EA47F43", run("Date :", BI) + run(" {{date}}"))
US = '<w:lang w:val="en-US"/>'
set_runs("5ED30B95", run("Distribution :", BI + US) + run(" {{distribution}}", US))

# New Location / Participants rows, cloned from the Distribution row.
dist_row = row_re("61703881").search(doc)
assert dist_row
extra = ""
for i, (label, key) in enumerate([("Location", "location"), ("Participants", "participants")]):
    r = dist_row.group(0)
    r = r.replace('w14:paraId="61703881"', f'w14:paraId="7A11C0{i}0"')
    r = r.replace('w14:paraId="5ED30B95"', f'w14:paraId="7A11C0{i}1"')
    r = r.replace(">Distribution :<", f">{label} :<").replace("{{distribution}}", "{{%s}}" % key)
    # rows between others: thin bottom border like the rows above
    r = r.replace('<w:bottom w:val="single" w:sz="8"', '<w:bottom w:val="single" w:sz="6"', 1)
    extra += r
doc = doc[: dist_row.start()] + extra + doc[dist_row.start():]

# --- Context -----------------------------------------------------------------
doc = re.sub(r'<w:commentRange(?:Start|End) w:id="\d+"/>', "", doc)
doc = re.sub(r'<w:r(?: [^>]*)?><w:rPr><w:rStyle w:val="CommentReference"/>(?:(?!</w:r>).)*?<w:commentReference w:id="\d+"/></w:r>', "", doc, flags=re.S)
set_runs("1879E336", run("{{CONTEXT}}", EN))

# --- Observations: heading, guidance, example image, caption, spacer ---------
replace_paras(
    ["4550DA44", "0E7BFE39", "3D986FDB", "358A1244", "143562EB"],
    '<w:p w14:paraId="7A11C100" w14:textId="77777777" w:rsidR="00DD218D" w:rsidRDefault="00DD218D">'
    + run("{{OBSERVATIONS}}") + "</w:p>",
)

# --- Actions -----------------------------------------------------------------
set_runs("7293ACAD", run("{{ACTIONS_NOTES}}", EN))
hdr = row_re("650EB432").search(doc)
h = hdr.group(0)
h = h.replace("<w:tr ", "<w:tr ", 1)
h = re.sub(r"(<w:tr [^>]*>)", r'\1<w:trPr><w:tblHeader/></w:trPr>', h, count=1)
h = h.replace('<w:tcPr><w:tcW w:w="6374" w:type="dxa"/></w:tcPr>',
              '<w:tcPr><w:tcW w:w="6374" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="D9E2F3"/></w:tcPr>')
h = h.replace('<w:tcPr><w:tcW w:w="1701" w:type="dxa"/></w:tcPr>',
              '<w:tcPr><w:tcW w:w="1701" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="D9E2F3"/></w:tcPr>')
h = h.replace('<w:tcPr><w:tcW w:w="1553" w:type="dxa"/></w:tcPr>',
              '<w:tcPr><w:tcW w:w="1553" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="D9E2F3"/></w:tcPr>')
h = h.replace('<w:rPr><w:lang w:val="en-GB"/></w:rPr><w:lastRenderedPageBreak/>', '<w:rPr><w:b/><w:bCs/><w:lang w:val="en-GB"/></w:rPr>')
h = h.replace('<w:r><w:rPr><w:lang w:val="en-GB"/></w:rPr><w:t>', '<w:r><w:rPr><w:b/><w:bCs/><w:lang w:val="en-GB"/></w:rPr><w:t>')
doc = doc[: hdr.start()] + h + doc[hdr.end():]

set_runs("0023C081", run("{{action}}", EN))
set_runs("769CBC46", run("{{responsible}}", EN))
set_runs("75EFB819", run("{{deadline}}", EN))
for pid in ("1A5C6F8F", "4AD831D7"):
    doc = row_re(pid).sub("", doc)

assert "highlight" not in doc, "highlighted example text left over"
assert "commentReference" not in doc
files["word/document.xml"] = doc.encode("utf-8")

# --- Remove comments, people and the example image ---------------------------
for n in ["word/comments.xml", "word/commentsExtended.xml", "word/commentsIds.xml",
          "word/commentsExtensible.xml", "word/people.xml", "word/media/image1.jpeg"]:
    files.pop(n, None)
rels = files["word/_rels/document.xml.rels"].decode()
for rid in ["rId8", "rId9", "rId10", "rId11", "rId12", "rId18"]:
    rels = re.sub(r'<Relationship Id="%s" [^>]*/>' % rid, "", rels)
files["word/_rels/document.xml.rels"] = rels.encode()
ct = files["[Content_Types].xml"].decode()
ct = re.sub(r'<Override PartName="/word/(comments|commentsExtended|commentsIds|commentsExtensible|people)\.xml"[^>]*/>', "", ct)
files["[Content_Types].xml"] = ct.encode()

# --- Document properties -----------------------------------------------------
core = files["docProps/core.xml"].decode()
core = re.sub(r"<dc:creator>[^<]*</dc:creator>", "<dc:creator>{{inspector}}</dc:creator>", core)
core = re.sub(r"<cp:lastModifiedBy>[^<]*</cp:lastModifiedBy>", "<cp:lastModifiedBy>{{inspector}}</cp:lastModifiedBy>", core)
core = re.sub(r"<dc:title>[^<]*</dc:title>|<dc:title/>", "<dc:title>{{title}}</dc:title>", core)
files["docProps/core.xml"] = core.encode()

# --- Write (content types first, no directory entries) -----------------------
with zipfile.ZipFile(DST, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", files.pop("[Content_Types].xml"))
    for n, data in files.items():
        if not n.endswith("/"):
            z.writestr(n, data)
print("wrote", DST)
