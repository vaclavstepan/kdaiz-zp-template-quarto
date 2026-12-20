#!/usr/bin/env python3
"""Testy šablony KDAIZ: vyrenderuje varianty startovacích projektů a zkontroluje výsledek.

Použití:
    python3 tests/run_tests.py            # všechny případy
    python3 tests/run_tests.py --quick    # jen PDF české knihy a validace
    python3 tests/run_tests.py cs-dp en   # vybrané případy (podle začátku jména)

Potřebuje quarto, lualatex, biber, poppler-utils (pdftotext, pdfinfo, pdffonts)
a Python s pikepdf; případ „manuscript“ navíc jupyter, numpy a matplotlib
(notebook se při testu znovu spočítá).
"""
import html as htmllib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STARTERS = {"cs": ROOT, "en": ROOT / "en", "manuscript": ROOT / "manuscript"}
IGNORE = shutil.ignore_patterns(".git", ".github", "en", "manuscript", "tests", "tools",
                                "_output", "_manuscript", ".quarto", "*.pdf.log")


def copy_starter(name, dest):
    src = STARTERS[name]
    shutil.copytree(src, dest, ignore=IGNORE)
    return dest


def edit_yaml(path, set_=None, delete=()):
    """Jednoduchá úprava prace.yml po řádcích: set_ = {klíč: hodnota}, delete = klíče.
    Klíč, který v souboru není, je chyba testu (překlep v testu se tak neztratí)."""
    lines = path.read_text(encoding="utf-8").splitlines()
    found = {k for k in list(set_ or {}) + list(delete)
             if any(re.match(rf"^\s*{re.escape(k)}:", l) for l in lines)}
    missing = set(list(set_ or {}) + list(delete)) - found
    if missing:
        raise KeyError(f"edit_yaml: v {path.name} chybí klíče {sorted(missing)}")
    out, skip_indent = [], None
    for line in lines:
        if skip_indent is not None:
            # vnořené řádky i položky seznamu na stejném odsazení jako klíč
            if line.strip() == "" or line.startswith(" " * (skip_indent + 1)) or line.lstrip().startswith("- ") and len(line) - len(line.lstrip()) >= skip_indent:
                continue
            skip_indent = None
        m = re.match(r"^(\s*)([\w-]+):", line)
        if m and m.group(2) in delete:
            skip_indent = len(m.group(1))
            continue
        if m and set_ and m.group(2) in set_:
            out.append(f"{m.group(1)}{m.group(2)}: {set_[m.group(2)]}")
            if re.search(r":\s*[|>]?\s*$", line):  # víceřádková hodnota → přeskočit
                skip_indent = len(m.group(1))
            continue
        out.append(line)
    path.write_text("\n".join(out) + "\n", encoding="utf-8")


def render(project, to=None, extra=(), file=None):
    cmd = ["quarto", "render"] + ([file] if file else []) + (["--to", to] if to else []) + list(extra)
    p = subprocess.run(cmd, cwd=project, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def pdf_text(pdf, first=None, last=None):
    cmd = ["pdftotext", "-layout"]
    if first:
        cmd += ["-f", str(first)]
    if last:
        cmd += ["-l", str(last)]
    return subprocess.run(cmd + [str(pdf), "-"], capture_output=True, text=True).stdout


def pdf_pages(pdf):
    out = subprocess.run(["pdftotext", "-layout", str(pdf), "-"], capture_output=True, text=True).stdout
    return out.split("\f")


def html_text(path):
    s = Path(path).read_text(encoding="utf-8")
    s = re.sub(r"<script.*?</script>|<style.*?</style>", "", s, flags=re.S)
    s = htmllib.unescape(re.sub(r"<[^>]+>", "", s))
    return re.sub(r"[ \t\r\n]+", " ", s)


def plain(path):
    """Text dokumentu Word nebo EPUB přes pandoc."""
    return subprocess.run(["quarto", "pandoc", str(path), "-t", "plain", "--wrap=none"],
                          capture_output=True, text=True).stdout


def xmp(pdf):
    """Metadata XMP z PDF (bez knihoven: hledá nekomprimovaný paket)."""
    data = Path(pdf).read_bytes()
    m = re.search(rb"<x:xmpmeta.*?</x:xmpmeta>", data, re.S)
    return m.group(0).decode("utf-8", "replace") if m else ""


def struct_langs(pdf):
    """Jazyky (/Lang) ve struktuře tagovaného PDF."""
    import pikepdf
    found, seen = set(), set()
    with pikepdf.open(pdf) as doc:
        stack = [doc.Root.get("/StructTreeRoot")]
        while stack:
            o = stack.pop()
            if isinstance(o, pikepdf.Dictionary):
                if o.objgen != (0, 0):
                    if o.objgen in seen:
                        continue
                    seen.add(o.objgen)
                if "/Lang" in o:
                    found.add(str(o.Lang))
                if "/K" in o:
                    stack.append(o.K)
            elif isinstance(o, pikepdf.Array):
                stack.extend(o)
    return found


def outline_titles(pdf):
    """Názvy všech záložek (outline) PDF."""
    import pikepdf
    titles = []
    with pikepdf.open(pdf) as doc:
        with doc.open_outline() as o:
            stack = list(o.root)
            while stack:
                item = stack.pop()
                titles.append(str(item.title))
                stack.extend(item.children)
    return titles


def pdf_info(pdf):
    out = subprocess.run(["pdfinfo", str(pdf)], capture_output=True, text=True).stdout
    return dict(re.findall(r"^([\w ]+):\s*(.*)$", out, re.M))


class Case:
    def __init__(self, name):
        self.name, self.failures, self.notes = name, [], []

    def check(self, cond, msg):
        if not cond:
            self.failures.append(msg)

    def contains(self, text, needle, where="PDF"):
        self.check(needle in text, f"{where} neobsahuje „{needle}“")

    def lacks(self, text, needle, where="PDF"):
        self.check(needle not in text, f"{where} obsahuje „{needle}“, i když nemá")


def common_pdf_checks(c, pdf, log, lang="cs"):
    info = pdf_info(pdf)
    c.check(info.get("Tagged") == "yes", "PDF není tagované")
    c.check(info.get("PDF version", "").startswith("2."), f"PDF verze {info.get('PDF version')} (čekáno 2.0)")
    c.check(bool(info.get("Title")), "PDF nemá titulek v metadatech")
    fonts = subprocess.run(["pdffonts", str(pdf)], capture_output=True, text=True).stdout.splitlines()[2:]
    not_emb = [f for f in fonts if len(f.split()) > 4 and f.split()[-5] != "yes"]
    c.check(not not_emb, f"nevložená písma: {not_emb}")
    c.check("lua" in info.get("Producer", "").lower(), f"PDF nevysázel LuaLaTeX (Producer: {info.get('Producer')})")
    pages = pdf_pages(pdf)
    # číslování: titulní list bez čísla, Obsah s viditelným číslem své strany
    toc_title = "Obsah" if lang == "cs" else "Contents"
    toc_idx = next((i for i, p in enumerate(pages) if p.strip().startswith(toc_title)), None)
    c.check(toc_idx is not None, f"nenalezena strana „{toc_title}“")
    if toc_idx is not None:
        last = [l.strip() for l in pages[toc_idx].splitlines() if l.strip()][-1]
        c.check(last == str(toc_idx + 1), f"strana {toc_title} nemá číslo {toc_idx + 1} (má „{last}“)")
    first_last = [l.strip() for l in pages[0].splitlines() if l.strip()][-1]
    c.check(first_last != "1", "titulní list má viditelné číslo strany")
    # žádná úvodní strana před Obsahem (ani přetečený abstrakt) nemá číslo
    for i in range(toc_idx or 0):
        lines = [l.strip() for l in pages[i].splitlines() if l.strip()]
        c.check(not lines or lines[-1] != str(i + 1), f"úvodní strana {i + 1} má viditelné číslo")
    # vložené prázdné strany nemají číslo
    for i, p in enumerate(pages):
        lines = [l.strip() for l in p.splitlines() if l.strip()]
        c.check(lines != [str(i + 1)], f"prázdná strana {i + 1} má viditelné číslo")
    # PDF je tagované, ale bez prohlášení o shodě s PDF/UA
    meta = xmp(pdf)
    c.check("dc:title" in meta, "nepodařilo se přečíst metadata XMP")
    c.lacks(meta, "pdfuaid:part", "XMP")
    return pages


TITLE_LABELS = {"cs": ["Autor", "Vedoucí práce", "Studijní program", "Specializace", "Rok"],
                "en": ["Author", "Supervisor", "Study programme", "Specialization", "Year"]}


def check_title_page(c, pages, lang="cs"):
    """Titulní list má přesně údaje z MP V05 čl. 11.2 a): v tabulce jen autor,
    vedoucí, program, specializace a rok (ne konzultanti ani akademický rok)."""
    labels = re.findall(r"^\s*([^\W\d][^:\n]{0,30}):(?:\s|$)", pages[0], re.M)
    c.check(labels == TITLE_LABELS[lang], f"údaje na titulním listu: {labels} (čekáno {TITLE_LABELS[lang]})")
    for s in (["Konzultant", "Akademický rok", "2025/2026"] if lang == "cs"
              else ["Consultant", "Academic year", "2025/2026"]):
        c.lacks(pages[0], s, "titulní list (MP V05 čl. 11.2 a))")


def case_cs_bp(tmp, c, formats=True):
    proj = copy_starter("cs", tmp / "cs-bp")
    edit_yaml(proj / "prace.yml", {"title-cs": '"Titulek z prace.yml"'})
    rc, log = render(proj, "kdaiz-pdf", ["-M", "keep-tex:true"])
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_output" / "prace.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log)
    text = "\f".join(pages)
    check_title_page(c, pages)
    for s in ["FAKULTA JADERNÁ A FYZIKÁLNĚ INŽENÝRSKÁ", "Katedra dozimetrie a aplikace ionizujícího záření"]:
        c.contains(pages[0].upper(), s.upper(), "titulní list (úplné názvy)")
    cz_abs = next((p for p in pages if "Název práce:" in p), "")
    c.contains(cz_abs, "Konzultant:", "česká strana s abstraktem (konzultant)")
    c.lacks(log, "nevejde na jednu stranu", "log (běžný titulní list)")
    for s in ["ČESKÉ VYSOKÉ UČENÍ TECHNICKÉ V PRAZE", "BAKALÁŘSKÁ PRÁCE", "Studijní program:",
              "Specializace:", "Rok:", "Vedoucí práce:", "Bachelor’s thesis",
              "Zadání práce", "Poděkování", "Obsah", "Literatura", "Příloha A", "Kapitola 5",
              "Obr. 2.1", "Tab. 2.1", "obr. 2.1", "tab. 2.1", "rov. 2.1", "kap. 4"]:
        c.contains(text, s)
    c.check(re.search(r"Kapitola 5\s+Závěr", text) is not None, "Závěr není číslovaná kapitola 5")
    c.lacks(text, "Bibliografie")
    # pořadí: titul, zadání, prohlášení, poděkování, CZ abstrakt, EN abstrakt, obsah
    order = ["BAKALÁŘSKÁ PRÁCE", "Zadání práce", "Prohlášení o samostatném", "Poděkování",
             "Název práce:", "Title:", "Obsah"]
    idx = [next((i for i, p in enumerate(pages) if s in p), -1) for s in order]
    c.check(idx == sorted(idx) and -1 not in idx, f"špatné pořadí úvodních stran: {list(zip(order, idx))}")
    c.contains(log, "nebyl nalezen, vkládám zástupnou stránku", "log")
    c.contains(log, "PDF zatím nesplňuje MP ČVUT V05 (počet nedostatků: 2", "log (souhrn)")
    c.lacks(log, "neznámý údaj", "log")
    c.lacks(log, "Missing alt text", "log")
    c.lacks(log, "[kdaiz] chybí", "log")
    c.check(re.search(r"Quartu \[1\]", text) is not None, "PDF necituje číselně v hranatých závorkách: „Quartu [1]“")
    c.check(re.search(r"najednou \[\d+, \d+\]", text) is not None, "PDF: více zdrojů má být „[3, 4]“")
    # kód se smí zalomit za spojovníkem, ale spojovník se na dalším řádku neopakuje
    c.check(re.search(r"@Fig-\s*zeslabeni dá", text) is not None, "PDF: chybí „@Fig-zeslabeni dá“")
    c.check(re.search(r"\n\s*-zeslabeni", text) is None, "PDF: spojovník v kódu se opakuje na dalším řádku")
    c.check(pdf_info(pdf).get("Title") == "Titulek z prace.yml", "titulek PDF se nebere z prace.yml")
    tex = next(proj.glob("*.tex"), None)
    if tex:
        t = tex.read_text(encoding="utf-8")
        c.check(t.count("\\printbibliography") == 1, "\\printbibliography není v .tex právě jednou")
        c.lacks(t, "cs\\_CZ", ".tex")
        c.contains(t, "sortlocale=auto", ".tex")
        c.contains(t, "tagging=on", ".tex")
        c.lacks(t, "pdfstandard=", ".tex")
        c.lacks(t, "math/setup=mathml-SE", ".tex")
    if not formats:
        return
    rc, log = render(proj)
    c.check(rc == 0, f"render všech formátů skončil chybou {rc}")
    for f in ["prace.docx", "prace.epub", "index.html", "kapitoly/metody.html"]:
        c.check((proj / "_output" / f).exists(), f"chybí výstup {f}")
    html = html_text(proj / "_output" / "kapitoly" / "teorie.html")
    c.contains(html, "(Posit Software, PBC [nedatováno])", "HTML (citace autor–rok)")
    apx = proj / "_output" / "prilohy" / "priloha-a.html"
    c.contains(html_text(apx), "Příloha A — Doplňková data", "HTML přílohy")
    lit = (proj / "_output" / "kapitoly" / "literatura.html").read_text(encoding="utf-8")
    c.contains(lit, "kdaiz.css", "HTML literatury (styl seznamu)")
    metody = (proj / "_output" / "kapitoly" / "metody.html").read_text(encoding="utf-8")
    c.check("1,5\u00a0mGy" in metody or "1,5&nbsp;mGy" in metody, "HTML neobsahuje převedené \\qty (1,5 mGy)")
    c.contains(metody, "¹³⁷Cs", "HTML (převod \\ce)")
    c.lacks(metody, "Abstrakt v češtině", "HTML kapitoly (abstrakt se nemá opakovat)")
    docx = plain(proj / "_output" / "prace.docx")
    c.contains(docx, "[1]", "Word (číselné citace)")
    c.contains(docx, "Dostupné z", "Word (ISO 690 česky)")
    c.contains(docx, "Příloha A — Doplňková data", "Word")
    c.lacks(docx, "Appendix", "Word")
    epub = plain(proj / "_output" / "prace.epub")
    c.contains(epub, "Příloha A — Doplňková data", "EPUB")
    c.contains(epub, "ÚSTAV PRO JAZYK ČESKÝ AV ČR", "EPUB (korporativní autor)")


def case_variant(tmp, c, typ, title_word, extra_set=None, delete=(), check=None):
    proj = copy_starter("cs", tmp / c.name)
    s = {"type": typ}
    s.update(extra_set or {})
    edit_yaml(proj / "prace.yml", s, delete)
    rc, log = render(proj, "kdaiz-pdf", ["-M", "keep-tex:true"])
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_output" / "prace.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log)
    c.contains(pages[0], title_word, "titulní list")
    if check:
        check(c, pages, log, proj)


def case_en(tmp, c):
    proj = copy_starter("en", tmp / "en")
    rc, log = render(proj, "kdaiz-pdf")
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_output" / "thesis.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log, lang="en")
    text = "\f".join(pages)
    check_title_page(c, pages, "en")
    for s in ["FACULTY OF NUCLEAR SCIENCES AND PHYSICAL ENGINEERING",
              "DEPARTMENT OF DOSIMETRY AND APPLICATION OF IONIZING RADIATION"]:
        c.contains(pages[0].upper(), s, "title page (full names)")
    for s in ["CZECH TECHNICAL UNIVERSITY IN PRAGUE", "BACHELOR’S THESIS", "Study programme:",
              "Year:", "References", "Appendix A", "Fig. 2.1", "Table 2.1", "Název práce:", "Abstrakt:"]:
        c.contains(text, s)
    en_i = next((i for i, p in enumerate(pages) if "Title:" in p), -1)
    cs_i = next((i for i, p in enumerate(pages) if "Název práce:" in p), -1)
    c.check(-1 < en_i < cs_i, "anglická strana s abstraktem má být před českou")
    c.contains(log, "not found, inserting a placeholder page", "log (anglická hlášení)")
    c.check(pdf_info(pdf).get("Subject") in ("Bachelor’s thesis", "Bachelor's thesis"),
            f"Subject = {pdf_info(pdf).get('Subject')}")
    rc, log = render(proj)
    c.check(rc == 0, "render všech formátů anglické verze skončil chybou")
    refs = html_text(proj / "_output" / "chapters" / "references.html")
    c.contains(refs, "Available from", "HTML literatury (anglický styl)")
    c.contains(refs, "Pro Git", "HTML literatury (velká písmena ve vlastních jménech)")
    c.check(re.search(r"2nd\sed\.", refs) is not None, "HTML literatury: vydání má být „2nd ed.“")
    docx = plain(proj / "_output" / "thesis.docx")
    c.check(re.search(r"^\[1\] ", docx, re.M) is not None, "Word: literatura má být číslovaná [1]")
    c.check(re.search(r"2nd\sed\.", docx) is not None, "Word: vydání má být „2nd ed.“")
    c.contains(docx, "Appendix A — Supplementary Data", "Word")


def case_en_accredited(tmp, c):
    # program akreditovaný v angličtině: abstrakt jen anglicky (MP V05 čl. 11.2 d)),
    # česká strana s abstraktem se netiskne a české údaje nejsou povinné
    proj = copy_starter("en", tmp / c.name)
    y = proj / "prace.yml"
    edit_yaml(y, delete=("title-cs", "programme-cs", "specialisation-cs", "keywords-cs", "abstract-cs"))
    t = y.read_text(encoding="utf-8")
    c.check("  # programme-lang: en\n" in t, "en/prace.yml nemá zakomentovaný programme-lang")
    y.write_text(t.replace("  # programme-lang: en\n", "  programme-lang: en\n"), encoding="utf-8")
    rc, log = render(proj, "kdaiz-pdf")
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_output" / "thesis.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log, lang="en")
    text = "\f".join(pages)
    check_title_page(c, pages, "en")
    c.contains(text, "Title:", "PDF (anglická strana s abstraktem)")
    c.lacks(text, "Název práce:", "PDF (česká strana se netiskne)")
    c.lacks(text, "[missing", "PDF")
    c.lacks(log, "required item", "log")
    c.lacks(log, "unknown item", "log")


def case_manuscript(tmp, c):
    proj = copy_starter("manuscript", tmp / "manuscript")
    shutil.rmtree(proj / "_freeze", ignore_errors=True)  # notebook se má opravdu spočítat
    rc, log = render(proj)
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_manuscript" / "index.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log)
    text = "\f".join(pages)
    for s in ["Příloha A", "Příloha B", "Obr. 2.1", "Obr. 2.2", "obr. 2.1", "obr. 2.2", "příloha A",
              "Literatura"]:
        c.contains(text, s)
    web = proj / "_manuscript" / "index.html"
    word = proj / "_manuscript" / "index.docx"
    c.check(web.exists(), "chybí web rukopisu")
    c.check(word.exists(), "chybí Word rukopisu")
    if web.exists():
        t = html_text(web)
        c.contains(t, "Příloha A — Doplňková data", "web rukopisu")
        c.contains(t, "příloha A", "web rukopisu (odkaz)")
    if word.exists():
        t = plain(word)
        c.contains(t, "Příloha B — Seznam elektronických příloh", "Word rukopisu")
        c.contains(t, "příloha A", "Word rukopisu (odkaz)")


def case_validation(tmp, c):
    proj = copy_starter("cs", tmp / "validace")
    edit_yaml(proj / "prace.yml", {"abstract-cs": '"Krátký abstrakt."', "keywords-en": "[short]",
                                   "title-cs": '"' + "Dlouhý název " * 15 + '"'}, delete=("supervisor",))
    with open(proj / "prace.yml", "a", encoding="utf-8") as f:
        f.write("  titel-en: preklep\n")
    (proj / "kapitoly" / "metody.qmd").write_text(
        (proj / "kapitoly" / "metody.qmd").read_text(encoding="utf-8")
        + "\n![Bez popisu](../obrazky/zeslabeni.png){width=20%}\n", encoding="utf-8")
    rc, log = render(proj, "kdaiz-pdf")
    c.check(rc == 0, f"render skončil chybou {rc}")
    for s in ["Abstrakt (abstract-cs) má", "Anglická klíčová slova (keywords-en) mají 5 znaků",
              "Název práce (title-cs) má", "čl. 3.2", "čl. 11.2 d)",
              "neznámý údaj „kdaiz.titel-en“", "kdaiz.supervisor", "Missing alt text"]:
        c.contains(log, s, "log")


def check_vu(c, pages, log, proj):
    text = "\f".join(pages)
    c.lacks(text, "Zadání práce", "PDF (VÚ bez zadání)")
    c.lacks(log, "chybí zadání", "log")
    c.contains(text, "Výzkumný úkol")
    c.contains(text, "Research project")


def check_print(c, pages, log, proj):
    c.check(pages[1].strip() == "", "v tiskové verzi má být za titulním listem prázdná strana")
    # kapitoly začínají na liché straně
    for i, p in enumerate(pages):
        if re.match(r"\s*Kapitola \d+", p):
            c.check(i % 2 == 0, f"kapitola na straně {i + 1} (sudé)")
    tex = next(proj.glob("*.tex"), None)
    if tex:
        t = tex.read_text(encoding="utf-8")
        c.contains(t, "twoside", ".tex")
        c.contains(t, "inner=35mm", ".tex")
        c.contains(t, "cvut-symbol-cb.pdf", ".tex (černé logo)")
        c.contains(t, "\\hypersetup{hidelinks}", ".tex")


def check_real_pdfs(c, pages, log, proj):
    text = "\f".join(pages)
    c.lacks(text, "Zde bude zadání", "PDF")
    c.lacks(log, "nebyl nalezen", "log")
    c.lacks(log, "nesplňuje MP", "log (vzorová práce s PDF z KOS splňuje MP)")
    # zadání, změnový formulář a prohlášení: tři vložené strany, jejich text zůstává
    # strojově čitelný (MP V05 čl. 2.2, kontrola v Theses)
    for i, token in zip((1, 2, 3), KOS_TOKENS.values()):
        c.contains(pages[i], token, f"vložená strana {i + 1} (text PDF z KOS)")
    c.contains(pages[4], "Poděkování", "pátá strana")


def check_mathml(c, pages, log, proj):
    tex = next(proj.glob("*.tex"), None)
    c.check(tex is not None and "math/setup=mathml-SE" in tex.read_text(encoding="utf-8"),
            "chybí tagging-setup={math/setup=mathml-SE}")


KOS_TOKENS = {"zadani.pdf": "ZADANIZKOSU", "zmenovy-formular.pdf": "ZMENAZKOSU",
              "prohlaseni.pdf": "PROHLASENIZKOSU"}


def prepare_real_pdfs(proj):
    # textová PDF jako z KOS, aby šlo ověřit, že text vložených stran zůstane čitelný
    tmp = proj / "_kos_tmp"
    tmp.mkdir()
    for name, token in KOS_TOKENS.items():
        (tmp / "t.tex").write_text("\\documentclass{article}\\begin{document}" + token
                                   + " testovaci text\\end{document}\n", encoding="utf-8")
        subprocess.run(["lualatex", "-interaction=nonstopmode", "t.tex"], cwd=tmp,
                       capture_output=True, text=True)
        shutil.copy(tmp / "t.pdf", proj / "dokumenty" / name)
    shutil.rmtree(tmp)


CASES = {
    "cs-bp": lambda t, c: case_cs_bp(t, c, formats=True),
    "cs-dp": lambda t, c: case_variant(t, c, "dp", "DIPLOMOVÁ PRÁCE",
                                       check=lambda c, p, l, pr: c.contains("\f".join(p), "Master’s thesis")),
    "cs-vu": lambda t, c: case_variant(t, c, "vu", "VÝZKUMNÝ ÚKOL", delete=("assignment", "declaration"),
                                       check=check_vu),
    "cs-print": lambda t, c: case_variant(t, c, "bp", "BAKALÁŘSKÁ PRÁCE", {"print": "true"}, check=check_print),
    "cs-mathml": lambda t, c: case_variant(t, c, "bp", "BAKALÁŘSKÁ PRÁCE", {"mathml": "true"}, check=check_mathml),
    "cs-real-pdfs": None,  # níže
    "validation": case_validation,
    "en": case_en,
    "en-accredited": case_en_accredited,
    "manuscript": case_manuscript,
    "single": None,  # níže
    "edge": None,
    "use-template": None,
}


def case_real_pdfs(tmp, c):
    proj = copy_starter("cs", tmp / c.name)
    prepare_real_pdfs(proj)
    edit_yaml(proj / "prace.yml", {"assignment": "[dokumenty/zadani.pdf, dokumenty/zmenovy-formular.pdf]"})
    rc, log = render(proj, "kdaiz-pdf")
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "_output" / "prace.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = common_pdf_checks(c, pdf, log)
    check_real_pdfs(c, pages, log, proj)


CASES["cs-real-pdfs"] = case_real_pdfs

SINGLE_YML = """kdaiz:
  type: {typ}
  title-cs: "Název práce"
  title-en: "Thesis title"
  author: "Jan Novák"
  supervisor: "doc. Ing. Vedoucí, Ph.D."
  consultants:
  consultant: ["Ing. První Konzultant", "Ing. Druhý Konzultant, Ph.D. (Státní ústav radiační ochrany, oddělení dozimetrie)"]
  programme-cs: "Jaderné inženýrství"
  programme-en: "Nuclear Engineering"
  specialisation-cs: "Aplikovaná fyzika ionizujícího záření"
  specialisation-en: "Applied Physics of Ionizing Radiation"
  year: 2026
  keywords-cs: [dozimetrie, ionizující záření, zeslabení]
  keywords-en: [dosimetry, ionizing radiation, attenuation]
  abstract-cs: "{abs_cs}"
  abstract-en: "{abs_en}"
  assignment: dokumenty/_zadani_.pdf
  declaration: dokumenty/chybi.pdf
"""

SINGLE_QMD = r"""---
metadata-files: [prace.yml]
lang: {lang}
format: {fmt}
---

# Kapitola

Viz @fig-a a @fig-b.

::: {{#nemecky lang=de}}
Deutscher Text.
:::

::: {{lang=en}}
English paragraph, \numrange{{3}}{{4}}.

![English figure.](obr.png){{#fig-b fig-alt="A plot." width=30%}}
:::

![Český obrázek.](obr.png){{#fig-a fig-alt="Graf." width=30%}}

::: {{.content-visible when-format="pdf" lang=en}}
Only in PDF.
:::

::: {{.callout-note}}
::: {{lang=en}}
English callout.
:::
:::

Jednotky: \qty{{5}}{{\percent}}, \qty{{1.5 \pm 0.1}}{{\gray}}, \num{{12345.678}}, \numrange{{1}}{{2}},
\qty{{1}}{{\gray\per\second}}, \qty{{9.81}}{{\metre\per\second\squared}}, \numlist{{1;2;3}}.

\ce{{Na+ + Cl- -> NaCl}}, \ce{{^{{60}}Co ->[\beta^-] ^{{60}}Ni}}, \ce{{NH4+}}, \ce{{\beta-}}, \ce{{Na+(aq)}}.

Exponent: \num{{1.23(4)e5}}, \num{{1.5 \pm 0.2 e3}}, \num{{2e-04}}, \qty{{90}}{{\degree}}.

::: {{lang=sk}}
Slovenský text, \numrange{{5}}{{6}}.
:::

\ce{{A -> B}}
"""


def single_project(tmp, name, lang="cs", typ="bp", fmt="kdaiz-pdf"):
    proj = tmp / name
    proj.mkdir()
    shutil.copytree(ROOT / "_extensions", proj / "_extensions")
    (proj / "dokumenty").mkdir()
    shutil.copy(ROOT / "_extensions" / "kdaiz" / "assets" / "cvut-symbol.pdf", proj / "dokumenty" / "_zadani_.pdf")
    shutil.copy(ROOT / "obrazky" / "zeslabeni.png", proj / "obr.png")
    abs_cs = "Abstrakt práce shrnuje cíle, metody, výsledky a závěry práce. " * 3
    abs_en = "The abstract summarizes the aims, methods, results and conclusions of the thesis. " * 3
    (proj / "prace.yml").write_text(SINGLE_YML.format(typ=typ, abs_cs=abs_cs, abs_en=abs_en), encoding="utf-8")
    (proj / "prace.qmd").write_text(SINGLE_QMD.format(lang=lang, fmt=fmt), encoding="utf-8")
    return proj


def case_single(tmp, c):
    # samostatný dokument: konzultanti jako seznam, markdown v cestě k PDF, jazyky, VÚ
    proj = single_project(tmp, "single-cs")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc == 0, f"render skončil chybou {rc}")
    pdf = proj / "prace.pdf"
    if not pdf.exists():
        c.failures.append("PDF nevzniklo"); c.notes.append(log[-1500:]); return
    pages = pdf_pages(pdf)
    text = "\f".join(pages)
    check_title_page(c, pages)
    cz_abs = next((p for p in pages if "Název práce:" in p), "")
    c.check(cz_abs.count("Konzultant:") == 2, "česká strana s abstraktem nemá dva konzultanty")
    c.contains(cz_abs, "oddělení dozimetrie", "česká strana s abstraktem (zalomený dlouhý údaj)")
    c.lacks(log, "Zadání: soubor", "log (cesta s podtržítky se má najít)")
    c.contains(log, "dokumenty/chybi.pdf", "log")
    c.contains(text, "Obr. 1.1: English figure.")
    c.contains(text, "Deutscher Text.")
    c.contains(text, "Only in PDF.")
    c.contains(text, "3 to 4", "PDF (rozsah v anglickém odstavci)")
    c.contains(text, "English callout.")
    c.contains(text, "1 až 2")
    c.contains(text, "5 až 6", "PDF (rozsah ve slovenském odstavci)")
    c.lacks(text, "numerical range")
    c.contains(text, "β", "PDF (řecká písmena v \\ce)")
    langs = struct_langs(pdf)
    c.check({"de", "en"} <= langs, f"odstavce s lang mají mít /Lang ve struktuře PDF, nalezeno {sorted(langs)}")
    # web: titulek stránky a převod jednotek
    rc, log = render(proj, "kdaiz-html", file="prace.qmd")
    c.check(rc == 0, f"HTML skončilo chybou {rc}")
    page = (proj / "prace.html").read_text(encoding="utf-8")
    c.contains(page, "<title>Název práce</title>", "HTML")
    t = html_text(proj / "prace.html")
    for s in ["5\u00a0%", "(1,5\u00a0±\u00a00,1)\u00a0Gy", "12\u202f345,678", "1\u00a0až\u00a02", "Gy\u202fs⁻¹", "A → B",
              "m\u202fs⁻²", "1, 2 a 3", "Na⁺ + Cl⁻ → NaCl", "⁶⁰Co →(β⁻) ⁶⁰Ni", "3\u00a0to\u00a04",
              "NH₄⁺", "β⁻", "Na⁺(aq)", "1,23(4)\u00a0×\u00a010⁵", "(1,5\u00a0±\u00a00,2)\u00a0×\u00a010³",
              "2\u00a0×\u00a010⁻⁴", "90°", "5\u00a0až\u00a06"]:
        c.contains(t, s, "HTML (převod jednotek)")
    # angličtina s regionem
    proj = single_project(tmp, "single-en-us", lang="en-US")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc == 0, f"lang: en-US skončilo chybou {rc}")
    if (proj / "prace.pdf").exists():
        c.contains(pdf_pages(proj / "prace.pdf")[0], "CZECH TECHNICAL UNIVERSITY IN PRAGUE", "titulní list en-US")
    # nepodporovaný jazyk práce: srozumitelná chyba
    proj = single_project(tmp, "single-sk", lang="sk")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc != 0, "lang: sk má skončit chybou")
    c.contains(log, "Šablona podporuje jen práce psané česky", "log (sk)")
    c.contains(log, "slovenský název zapište do title-cs", "log (sk: postup pro slovenskou práci)")
    c.lacks(log, "LaTeX Error", "log (sk: má skončit před LaTeXem)")
    proj = single_project(tmp, "single-CS", lang="CS")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc != 0, "lang: CS má skončit chybou")
    c.contains(log, "malými písmeny", "log (CS)")
    c.lacks(log, "LaTeX Error", "log (CS: má skončit před LaTeXem)")
    proj = single_project(tmp, "single-cs_CZ", lang="cs_CZ")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc != 0, "lang: cs_CZ má skončit chybou")
    c.contains(log, "se spojovníkem", "log (cs_CZ)")
    c.lacks(log, "LaTeX Error", "log (cs_CZ: má skončit před LaTeXem)")
    # seznamy a cesty s diakritikou
    proj = single_project(tmp, "single-lists")
    for n in ["zadání ř.pdf", "prohlášení 1.pdf", "prohlášení 2.pdf"]:
        shutil.copy(ROOT / "_extensions" / "kdaiz" / "assets" / "cvut-symbol.pdf", proj / "dokumenty" / n)
    y = (proj / "prace.yml").read_text(encoding="utf-8")
    y = y.replace('supervisor: "doc. Ing. Vedoucí, Ph.D."', 'supervisor: ["doc. Ing. Vedoucí, Ph.D.", "Mgr. Nadbytečný"]')
    y = y.replace("  consultants:\n", '  consultants:\n    - workplace: "Bez jména"\n    - name: "Dr. Třetí"\n      email: "x@example.org"\n')
    y = y.replace("assignment: dokumenty/_zadani_.pdf", 'assignment: "dokumenty/zadání ř.pdf"')
    y = y.replace("declaration: dokumenty/chybi.pdf", 'declaration: ["dokumenty/prohlášení 1.pdf", "dokumenty/prohlášení 2.pdf"]')
    (proj / "prace.yml").write_text(y, encoding="utf-8")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc == 0, f"seznamy: render skončil chybou {rc}")
    for s in ["má být jeden vedoucí", "chybí jméno (name)", "neznámý údaj „email“"]:
        c.contains(log, s, "log (seznamy)")
    c.lacks(log, "nebyl nalezen", "log (cesty s diakritikou a mezerou)")
    if (proj / "prace.pdf").exists():
        pages = pdf_pages(proj / "prace.pdf")
        c.lacks(pages[0], "Nadbytečný", "titulní list (jen první vedoucí)")
        c.lacks(pages[0], "Dr. Třetí", "titulní list (konzultanti na něm nejsou)")
        c.contains(next((p for p in pages if "Název práce:" in p), ""), "Dr. Třetí",
                   "česká strana s abstraktem (konzultant)")
        # titulní list, zadání, 2× prohlášení, 2 abstrakty, obsah
        c.contains(pages[6], "Obsah", "7. strana (za dvěma stranami prohlášení)")
    # výzkumný úkol: zástupná stránka bez KOS
    proj = single_project(tmp, "single-vu", typ="vu")
    rc, log = render(proj, file="prace.qmd")
    c.check(rc == 0, f"VÚ skončil chybou {rc}")
    if (proj / "prace.pdf").exists():
        c.contains(pdf_text(proj / "prace.pdf"), "Zde bude prohlášení o samostatném zpracování výzkumného úkolu")
    c.lacks(log, "stažený z KOS", "log VÚ")


def case_use_template(tmp, c):
    # co se zkopíruje příkazem quarto use template (.quartoignore, licence rozšíření)
    for name, src, must in [("ut-cs", ROOT, ["prace.yml", "kapitoly/teorie.qmd", ".gitignore"]),
                            ("ut-en", ROOT / "en", ["prace.yml", "chapters/theory.qmd", ".gitignore"]),
                            ("ut-ms", ROOT / "manuscript", ["prace.yml", "notebooks/zeslabeni.qmd", ".gitignore"])]:
        d = tmp / name
        d.mkdir()
        p = subprocess.run(["quarto", "use", "template", str(src), "--no-prompt"], cwd=d,
                           capture_output=True, text=True)
        c.check(p.returncode == 0, f"{name}: quarto use template skončil chybou {p.returncode}")
        for f in must + ["_extensions/kdaiz/_extension.yml", "_extensions/kdaiz/LICENSE"]:
            c.check((d / f).exists(), f"{name}: chybí {f}")
        for f in ["en", "manuscript", "tests", "tools", ".github", ".quartoignore", "README.md"]:
            c.check(not (d / f).exists(), f"{name}: zkopírovalo se {f}")


CASES["single"] = case_single

EDGE_BIB = """@book{knuth, author = {Knuth, Donald E.}, title = {The {TeX}book}, year = {1984}, publisher = {Addison-Wesley}}
@book{lamport, author = {Lamport, Leslie}, title = {{LaTeX}}, year = {1994}, publisher = {Addison-Wesley}}
"""


def edge_project(tmp, name, front="", body="", yml_edit=None, subdir=None):
    """Samostatný dokument s údaji ze SINGLE_YML, vlastním záhlavím a textem."""
    proj = single_project(tmp, name)
    (proj / "literatura.bib").write_text(EDGE_BIB, encoding="utf-8")
    if yml_edit:
        y = (proj / "prace.yml").read_text(encoding="utf-8")
        (proj / "prace.yml").write_text(yml_edit(y), encoding="utf-8")
    doc = proj / (subdir or ".") / "doc.qmd"
    doc.parent.mkdir(exist_ok=True)
    meta = "../prace.yml" if subdir else "prace.yml"
    bib = "../literatura.bib" if subdir else "literatura.bib"
    doc.write_text(f"---\nmetadata-files: [{meta}]\nbibliography: {bib}\n{front}---\n\n# Úvod\n\n"
                   f"Citace [@knuth], více [viz @knuth, s. 3; @lamport, s. 7].\n\n{body}\n", encoding="utf-8")
    if subdir:
        (proj / "_quarto.yml").write_text("project:\n  type: default\n", encoding="utf-8")
    return proj, doc.relative_to(proj).as_posix()


def case_edge(tmp, c):
    def ok(rc, log, msg):
        c.check(rc == 0, msg)
        if rc != 0:
            c.notes.append(log[-1500:])

    # citace jinak než přes biblatex: PDF se musí přeložit
    # (citeproc: ISO 690 z CSL jako ve Wordu; natbib: číselně)
    for method, want in [("citeproc", "KNUTH"), ("natbib", "Citace [1]")]:
        proj, f = edge_project(tmp, f"edge-{method}", front=f"cite-method: {method}\n")
        rc, log = render(proj, "kdaiz-pdf", file=f)
        ok(rc, log, f"cite-method: {method} skončilo chybou {rc}")
        if (proj / "doc.pdf").exists():
            c.contains(pdf_text(proj / "doc.pdf"), want, f"PDF (cite-method: {method})")
    proj, f = edge_project(tmp, "edge-biblatex")
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"biblatex skončil chybou {rc}")
    if (proj / "doc.pdf").exists():
        t = pdf_text(proj / "doc.pdf")
        c.contains(t, "[viz 1, s. 3; 2, s. 7]", "PDF (více citací s upřesněním)")
        # seznam literatury bez ::: {#refs}: nadpis „Literatura“ a položka v obsahu
        c.lacks(t, "Bibliografie", "PDF (nadpis seznamu literatury)")
        c.check("Literatura" in outline_titles(proj / "doc.pdf"), "seznam literatury chybí v záložkách PDF")
    # úsek v jazyce psaném jiným písmem než latinkou: upozornění na písmo; v čistém TinyTeX
    # musí Quarto doinstalovat babel-russian a dělení slov
    proj, f = edge_project(tmp, "edge-cyrillic", body="Text [слово]{lang=ru}.")
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"lang=ru skončilo chybou {rc}")
    c.contains(log, "jiným písmem než latinkou", "log (ruština)")
    # dokument v podadresáři, autor zapsaný jako v Quartu, víceřádkové údaje
    def shapes(y):
        y = y.replace('author: "Jan Novák"', 'author:\n    - name: "Jan Novák"')
        y = y.replace('supervisor: "doc. Ing. Vedoucí, Ph.D."', 'supervisor: >\n    doc. Ing. Vedoucí, Ph.D.')
        y = y.replace("  consultants:\n", "  consultants:\n    - |\n      Ing. Blokový Konzultant\n")
        return y.replace("declaration: dokumenty/chybi.pdf", "declaration: dokumenty/_zadani_.pdf")
    proj, f = edge_project(tmp, "edge-sub", yml_edit=shapes, subdir="kap")
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"dokument v podadresáři skončil chybou {rc}")
    c.lacks(log, "nebyl nalezen", "log (PDF z KOS vůči kořeni projektu)")
    pdf = proj / "kap" / "doc.pdf"
    if pdf.exists():
        pp = pdf_pages(pdf)
        first = pp[0]
        for s in ["Jan Novák", "doc. Ing. Vedoucí, Ph.D."]:
            c.contains(first, s, "titulní list (tvary údajů)")
        c.contains(next((p for p in pp if "Název práce:" in p), ""), "Ing. Blokový Konzultant",
                   "česká strana s abstraktem (konzultant zapsaný blokem)")
        c.lacks(first, "true", "titulní list")
    # chybný zápis jednotky na webu: varování, že zmizí i text za ním
    proj, f = edge_project(tmp, "edge-mal", body="Před \\qty{1.5} y z.\n\nDalší odstavec.")
    rc, log = render(proj, "kdaiz-html", file=f)
    ok(rc, log, f"HTML s chybným zápisem skončilo chybou {rc}")
    c.contains(log, "zmizí i text za ním", "log (chybný zápis)")
    # přílohy na webu: jen první má .appendix, pořadí zůstává; \appendixname není \appendix
    apx = ("```{=latex}\n\\renewcommand{\\appendixname}{Příloha}\n```\n\n# Teorie\n\nT.\n\n"
           "# První {.appendix}\n\nA.\n\n# Druhá\n\nB.\n")
    proj, f = edge_project(tmp, "edge-apx", body=apx)
    rc, log = render(proj, "kdaiz-html", file=f)
    ok(rc, log, f"HTML s přílohami skončilo chybou {rc}")
    if (proj / "doc.html").exists():
        t = html_text(proj / "doc.html")
        a, b = t.find("Příloha A — První"), t.find("Příloha B — Druhá")
        c.check(0 <= a < b, "přílohy na webu mají být A, B v pořadí zdroje")
        c.lacks(t, "— Teorie", "HTML (kapitola před .appendix není příloha)")
    # velmi dlouhý podnázev: titulní list přeteče a šablona na to upozorní;
    # akademický rok se na titulní list nedává (MP V05 čl. 11.2 a))
    def long_sub(y):
        sub = " ".join(["velmi dlouhý podnázev práce o dozimetrii ionizujícího záření"] * 20)
        y = y.replace('  title-en: "Thesis title"\n', f'  title-en: "Thesis title"\n  subtitle-cs: "{sub}"\n')
        return y.replace("  year: 2026\n", '  year: 2026\n  academic-year: "2025/2026"\n')
    proj, f = edge_project(tmp, "edge-title", yml_edit=long_sub)
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"dlouhý podnázev skončil chybou {rc}")
    c.contains(log, "nevejde na jednu stranu", "log (dlouhý titulní list)")
    c.contains(log, "kdaiz.academic-year se neuvádí", "log (akademický rok)")
    c.lacks(log, "neznámý údaj", "log (akademický rok není překlep)")
    if (proj / "doc.pdf").exists():
        pp = pdf_pages(proj / "doc.pdf")
        c.lacks("\f".join(pp), "2025/2026", "PDF (akademický rok)")
        c.check("Rok:" not in pp[0], "heuristika: titulní list s velmi dlouhým podnázvem má opravdu přetéct")


    # chybějící druh práce, program a specializace, rok jako akademický rok, podnázev jen anglicky
    def gaps(y):
        y = y.replace("  type: bp\n", "").replace('  programme-cs: "Jaderné inženýrství"\n', "")
        y = re.sub(r"  specialisation-(cs|en): .*\n", "", y)
        y = y.replace("  year: 2026\n", '  year: "2025/2026"\n')
        return y.replace('  title-en: "Thesis title"\n', '  title-en: "Thesis title"\n  subtitle-en: "Only English"\n')
    proj, f = edge_project(tmp, "edge-gaps", yml_edit=gaps)
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"chybějící údaje: render skončil chybou {rc}")
    for s in ["chybí kdaiz.type", "chybí povinný údaj „kdaiz.programme-cs“", "ne akademický rok",
              "chybí specializace", "podnázev je uveden jen anglicky"]:
        c.contains(log, s, "log (chybějící údaje)")
    if (proj / "doc.pdf").exists():
        first = pdf_pages(proj / "doc.pdf")[0]
        c.contains(first, "[chybí kdaiz.programme-cs]", "titulní list (značka chybějícího údaje)")
        c.contains(first, "BAKALÁŘSKÁ PRÁCE", "titulní list (výchozí druh práce)")
        c.contains(first, "[chybí rok vytvoření, kdaiz.year]", "titulní list (rok se nehádá)")
        c.lacks(first, "2025/2026", "titulní list")
        c.lacks(first, "Only English", "titulní list (podnázev v jazyce práce)")
    # neplatný druh práce: render se zastaví, špatný druh nesmí na titulní list
    proj, f = edge_project(tmp, "edge-type", yml_edit=lambda y: y.replace("  type: bp\n", "  type: diplomova\n"))
    rc, log = render(proj, "kdaiz-pdf", file=f)
    c.check(rc != 0, "neplatný kdaiz.type má render zastavit")
    c.contains(log, "kdaiz.type musí být bp, dp nebo vu", "log (neplatný druh práce)")
    # klíčová slova s příkazy LaTeXu a vzorci: nesmí zmizet ani se vytisknout jako zdrojový kód
    def kw_tex(y):
        y = y.replace("  keywords-cs: [dozimetrie, ionizující záření, zeslabení]\n",
                      "  keywords-cs: 'dozimetrie, \\ce{^{137}Cs}; $\\gamma$ záření, \\qty{1,5}{\\milli\\gray}'\n")
        return y.replace("  keywords-en: [dosimetry, ionizing radiation, attenuation]\n",
                         "  keywords-en:\n    - dosimetry\n    - \\ce{^{60}Co}\n    - ionizing radiation\n")
    proj, f = edge_project(tmp, "edge-kw", yml_edit=kw_tex)
    rc, log = render(proj, "kdaiz-pdf", file=f)
    ok(rc, log, f"klíčová slova s LaTeXem: render skončil chybou {rc}")
    c.lacks(log, "chybí povinný údaj „kdaiz.keywords", "log (klíčová slova s LaTeXem)")
    if (proj / "doc.pdf").exists():
        pp = pdf_pages(proj / "doc.pdf")
        cs = re.sub(r"\s+", " ", next((p for p in pp if "Klíčová slova:" in p), ""))
        en = re.sub(r"\s+", " ", next((p for p in pp if "Keywords:" in p), ""))
        for s in ["dozimetrie", "137Cs", "záření", "1,5 mGy"]:
            c.contains(cs, s, "česká klíčová slova (LaTeX v řetězci)")
        c.check("γ záření" in cs or "𝛾 záření" in cs, "česká klíčová slova: vzorec $\\gamma$ chybí")
        c.lacks(cs, "gamma", "česká klíčová slova (vzorec jako zdrojový kód)")
        for s in ["dosimetry", "60Co", "ionizing radiation"]:
            c.contains(en, s, "anglická klíčová slova (položka jen s \\ce)")
    # final: true a chybějící prohlášení z KOS: render se zastaví
    proj, f = edge_project(tmp, "edge-final", yml_edit=lambda y: y + "  final: true\n")
    rc, log = render(proj, "kdaiz-pdf", file=f)
    c.check(rc != 0, "final: true s chybějícím prohlášením má render zastavit")
    c.contains(log, "Render zastavila volba final: true", "log (final)")


CASES["edge"] = case_edge
CASES["use-template"] = case_use_template


def main(argv):
    quick = "--quick" in argv
    wanted = [a for a in argv if not a.startswith("--")]
    names = list(CASES)
    if quick:
        names = ["cs-bp", "validation"]
        CASES["cs-bp"] = lambda t, c: case_cs_bp(t, c, formats=False)
    if wanted:
        names = [n for n in names if any(n.startswith(w) for w in wanted)]
        if not names:
            print("žádný případ neodpovídá: " + " ".join(wanted) + "\nk dispozici: " + " ".join(CASES))
            return 2
    failed = 0
    with tempfile.TemporaryDirectory(prefix="kdaiz-test-") as d:
        tmp = Path(d)
        for n in names:
            c = Case(n)
            print(f"▶ {n} …", flush=True)
            try:
                CASES[n](tmp, c)
            except Exception as e:  # noqa: BLE001
                c.failures.append(f"výjimka: {e!r}")
            if c.failures:
                failed += 1
                print(f"✗ {n}")
                for f in c.failures:
                    print(f"    - {f}")
                for note in c.notes:
                    print("    " + note.replace("\n", "\n    "))
            else:
                print(f"✓ {n}")
    print(f"\n{len(names) - failed}/{len(names)} případů prošlo")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
