# Šablona závěrečné práce KDAIZ FJFI ČVUT v Praze pro Quarto

Šablona bakalářské práce, diplomové práce a výzkumného úkolu na Katedře
dozimetrie a aplikace ionizujícího záření (KDAIZ) FJFI ČVUT v Praze, česky
i anglicky, v systému [Quarto](https://quarto.org). Literaturu bere ze Zotera
(Better BibTeX). Vychází z [LaTeXové šablony KDAIZ](https://github.com/vaclavstepan/kdaiz-zp-template)
a z požadavků metodického pokynu ČVUT_MP_2023_06_V05, Bílé knihy FJFI
a [stránky KDAIZ „Jak psát závěrečnou práci“](https://kdaiz.fjfi.cvut.cz/cz/studium/jak-psat-zaverecnou-praci).
Kde se tyto zdroje liší, řídí se šablona metodickým pokynem ČVUT: titulní
list obsahuje přesně údaje z jeho čl. 11.2 a); konzultanti (Zásady studia FJFI
v Bílé knize, čl. 7 odst. 6) a pracoviště vedoucího a konzultantů (doplněk
šablony) jsou jen na stranách s abstraktem.

*English summary at the end.*

## Co šablona umí

- **PDF k odevzdání do KOS** (LuaLaTeX): titulní list přesně s údaji, které
  vyjmenovává MP ČVUT V05 čl. 11.2 a) (úplný název ČVUT, fakulty a katedry,
  logo ČVUT, druh práce, název a případný podnázev v jazyce práce, autor,
  vedoucí práce, studijní program, specializace, rok vytvoření; nic dalšího,
  tedy ani konzultanti a akademický rok), zadání a případné změnové formuláře
  z KOS, prohlášení z KOS, poděkování, strany s abstraktem česky i anglicky
  (v programu akreditovaném v angličtině jen anglicky, MP V05 čl. 11.2 d)),
  obsah, kapitoly, literatura ve stylu ČSN ISO 690 (biblatex-iso690), přílohy
  číslované písmeny.
- Logem ČVUT na titulním listu je znak (lev s odpichovacím kružidlem), stejně
  jako v oficiální šabloně titulní strany závěrečné práce ČVUT a na deskách
  závěrečných prací podle Grafického manuálu ČVUT (oddíl 3.26), na který
  odkazuje MP V05 čl. 11.1.
- Stránky se počítají od titulního listu, číslo je vidět až od obsahu.
  Úvod je nečíslovaný, závěr je číslovaná kapitola.
- **Další výstupy:** web (HTML), EPUB a Word. Ty nemají titulní list
  a strany s abstrakty; slouží ke čtení a k připomínkám, ne k odevzdání.
- **Kontroly při překladu do PDF:** chybějící povinné údaje (v PDF je místo
  nich vidět značka „[chybí …]“), mimo jiné druh práce, studijní program
  a specializace (u Jaderného inženýrství povinná; uvedená jen v jednom jazyce),
  rok vytvoření (akademický rok místo něj šablona nepřijme a v PDF ho označí), délka abstraktu
  (150–4000 znaků) a klíčových slov (česky ≥ 20, anglicky ≥ 30, nejvýše 1000
  znaků), délka názvu (≤ 180 znaků), chybějící zadání nebo prohlášení,
  nepoužitelné názvy souborů, překlepy v názvech údajů. Na konci šablona
  nedostatky podle MP shrne; s `final: true` se render zastaví. Quarto navíc
  hlásí obrázky bez alternativního textu.
- Přístupnost: tagované PDF 2.0 se strukturou podle PDF/UA-2 (bez prohlášení
  o shodě, viz níže), jazyk odstavců, alternativní texty obrázků, nepovinně
  MathML pro vzorce.
- Verze pro tisk jedním přepínačem (oboustranně, vazební okraj, černé odkazy a logo).

## Tři varianty

| Varianta | Příkaz | Pro koho |
|:--|:--|:--|
| kniha česky | `quarto use template vaclavstepan/kdaiz-zp-template-quarto` | výchozí volba, každá kapitola v samostatném souboru |
| kniha anglicky | `quarto use template vaclavstepan/kdaiz-zp-template-quarto/en` | práce psaná anglicky |
| rukopis česky | `quarto use template vaclavstepan/kdaiz-zp-template-quarto/manuscript` | práce s výpočty v noteboocích (Python), [Quarto manuscript](https://quarto.org/docs/manuscripts/) |

Příkaz spusťte v novém prázdném adresáři. Quarto se zeptá, zda šabloně
důvěřujete, zda má vytvořit podadresář (v prázdném adresáři stačí odpovědět
„ne“) a zda smí nainstalovat rozšíření `_extensions/kdaiz`. Pak do adresáře
zkopíruje ukázkovou práci.

## Instalace

1. **Quarto 1.11 nebo novější:** <https://quarto.org/docs/get-started/>.
2. **TeX Live 2025 nebo novější** (kvůli tagovanému PDF), buď celé
   [TeX Live](https://tug.org/texlive/) / MiKTeX, nebo menší TinyTeX:
   `quarto install tinytex`. Chybějící balíčky Quarto při prvním překladu
   doinstaluje samo. Ručně je lze doinstalovat příkazem
   `tlmgr install biber biblatex biblatex-iso690 luavlna pdfpages translations siunitx mhchem csquotes babel-czech babel-english hyphen-czech selnolig latex-lab tagpdf luamml`.
   Překládá se vždy **LuaLaTeXem**; XeLaTeX ani pdfLaTeX šablona nepodporuje.
3. **Editor:** [VS Code](https://code.visualstudio.com/) nebo [Positron](https://positron.posit.co/)
   s rozšířením Quarto, případně RStudio.
4. **Zotero 8 a [Better BibTeX](https://retorque.re/zotero-better-bibtex/)**
   (Better BibTeX už Zotero 7 nepodporuje):
   pravým tlačítkem na kolekci s literaturou → *Exportovat kolekci…* → formát
   **Better BibLaTeX**, zaškrtnout **Keep updated** a uložit jako `literatura.bib`
   do adresáře práce. Zotero pak soubor průběžně aktualizuje.
5. Jen pro rukopis s notebooky: Python 3 s balíčky `jupyter`, `numpy`, `matplotlib`.

## Jak psát práci

1. Vyplňte údaje o práci v **`prace.yml`** (typ práce `bp`/`dp`/`vu`, názvy,
   autor, vedoucí, konzultanti, studijní program a specializace česky
   i anglicky, rok, klíčová slova, abstrakty, poděkování). Komentáře v souboru
   vysvětlují každý údaj. Z těchto údajů se berou i název a autor v metadatech
   PDF, EPUB a Wordu.
2. Do adresáře `dokumenty/` uložte z KOS **zadání** (stačí prostá kopie, MP V05
   čl. 3.11), případný **změnový formulář** a podepsané **prohlášení**. Vkládejte
   PDF tak, jak je KOS vygeneroval, ne skeny. U práce psané anglicky stáhněte
   anglickou verzi prohlášení. Dokud soubory chybí, šablona vloží zástupné
   stránky a upozorní na to.
3. Pište kapitoly v `kapitoly/*.qmd`, přílohy v `prilohy/*.qmd`; jejich pořadí je
   v `_quarto.yml`. Názvy kapitol jsou jen příklad.
4. Náhled: `quarto preview`. PDF k odevzdání: `quarto render --to kdaiz-pdf`.
   Všechny formáty: `quarto render`. Výstupy jsou v `_output/` (rukopis:
   `_manuscript/`). Nedostatky podle MP V05 (chybějící údaje, zadání či
   prohlášení, délky abstraktu a klíčových slov) šablona hlásí a na konci
   shrne. Před odevzdáním nastavte v `prace.yml` `final: true`: render se pak
   při každém takovém nedostatku zastaví.

### Užitečné zápisy

| Co | Zápis | Výsledek v PDF |
|:--|:--|:--|
| citace | `[@klic]`, `[@a; @b]`, `[@klic, s. 12]` | [1], [2, 3], [1, s. 12] |
| odkaz na obrázek / tabulku / rovnici | `@fig-graf`, `@tbl-data`, `@eq-zeslabeni` | obr. 2.1, tab. 2.1, rov. 2.1 |
| na začátku věty | `@Fig-graf` | Obr. 2.1 |
| odkaz na kapitolu | `@sec-metody`, jen číslo: `[-@sec-metody]` | kap. 2, 2 |
| nečíslovaný nadpis (úvod) | `[v úvodu](#sec-uvod)` | odkaz s vlastním textem |
| nezlomitelná mezera | `1,5\ Gy` | 1,5 Gy (nerozdělí se na konci řádku) |
| jednotky a nuklidy | `\qty{1,5}{\milli\gray}`, `\numrange{1}{2}`, `\ce{^{137}Cs}` | 1,5 mGy, 1 až 2, ¹³⁷Cs; v HTML a Wordu převedeno na text |
| odstavec v jiném jazyce | `::: {lang=en}` … `:::` | správné dělení slov a jazyk pro čtečky |
| obrázek | `![Popisek.](../obrazky/x.png){#fig-x fig-alt="Popis pro nevidomé."}` | popisek pod obrázkem |

- Zkratky „obr.“, „tab.“, „rov.“, „kap.“ se nemusí skloňovat, proto je šablona
  používá v odkazech. Popisky jsou „Obr.“ a „Tab.“, kapitoly a přílohy
  „Kapitola 1“, „Příloha A“ (i v odstavci v jiném jazyce).
- Nezlomitelné mezery za jednopísmennými předložkami a spojkami doplňuje v PDF
  balíček `luavlna` sám.
- Každý obrázek potřebuje alternativní text (`fig-alt`).
- Seznam zkratek je v knize tabulka na začátku `index.qmd`; nepotřebujete-li ho,
  smažte ho. **Seznam obrázků a tabulek** za obsahem (v PDF a ve Wordu) zapnete
  v `_quarto.yml` řádky `lof: true` a `lot: true` (jsou tam zakomentované).
- **Elektronické přílohy** (data, kódy) se vkládají do KOS zvlášť, v libovolném
  formátu; souborů včetně PDF práce může být nejvýše 50, celkem nejvýše 1 GB
  (MP V05 čl. 2.3 a 2.4). Seznam je v příloze. KOS soubory po vložení
  přejmenuje (čl. 5.2), proto u každé přílohy popište její obsah, ne jen název
  souboru. Přílohy se po obhajobě zveřejní spolu s prací v Digitální knihovně
  ČVUT (čl. 9.5); odklad zpřístupnění práce platí automaticky i pro přílohy
  (čl. 4.3) a žádá se o něj předem (čl. 4.1 a 4.2; na FJFI nejpozději 30 dní
  před odevzdáním, Zásady studia čl. 7 odst. 9).
- **Umělá inteligence** (MP V05 čl. 5.11 a 5.12, Rámcová pravidla používání UI
  na ČVUT čl. 4.1): přípustnou míru použití UI určuje vedoucí práce. Každou část
  práce (text, obrázek, kód…), kterou vygeneroval nástroj UI, je nutné na místě
  označit, např. poznámkou v popisku „Vygenerováno nástrojem … (verze …, datum …)“.
  Nástroj použitý jen k úpravě či přeformulování textu nebo k návrhu osnovy
  uveďte (který a k čemu) v prohlášení o využití UI (`ai-statement` v
  `prace.yml`); Rámcová pravidla to požadují v seznamu použitého softwaru, který
  šablona samostatně nemá. Použití UI jen ke kontrole gramatiky podle
  Rámcových pravidel uvádět nemusíte, ani v práci, ani v prohlášení v KOS. Při
  každém jiném použití UI zvolte v prohlášení v KOS, že jste nástroje UI
  použili. Prohlášení přímo v práci je nepovinné, ale doporučené (MP č. 2/2024
  čl. 6.4). Pokud ho v práci neuvedete, má se podle téhož článku za to, že jste
  práci vypracovali bez pomoci nástrojů UI; použili-li jste je k něčemu jinému
  než ke kontrole gramatiky, prohlášení tedy uveďte. Prohlášení v práci
  nenahrazuje prohlášení v KOS.
- **Literatura:** výchozí je číselný styl ČSN ISO 690. Chce-li vedoucí styl
  autor–rok, nastavte pro PDF `biblio-style: iso-authoryear` a pro EPUB a Word
  `csl: _extensions/kdaiz/csl/iso690-author-date-cs.csl`. Vlastní jména v názvech
  anglických zdrojů chraňte v Zoteru nebo v `.bib` složenými závorkami
  (`Pro {Git}`), jinak je anglický styl na webu a ve Wordu převede na malá písmena.
  `cite-method` pro PDF neměňte: s `citeproc` vypadá PDF jako Word (číselný
  styl ISO 690 z CSL), `natbib` styly ISO 690 nezná a šablona použije `unsrtnat`.

### Práce psaná anglicky, výzkumný úkol, tisk

- **Anglicky:** začněte variantou `/en`. Titulní list je anglicky (MP V05
  čl. 11.2 a)). V programu akreditovaném v češtině je povinná i česká strana
  s abstraktem, proto vyplňte údaje v obou jazycích. V programu akreditovaném
  v angličtině nastavte `programme-lang: en`: MP V05 čl. 11.2 d) tam vyžaduje
  abstrakt a klíčová slova anglicky a šablona se drží právě tohoto výčtu,
  takže českou stranu netiskne. Bílá kniha FJFI (Zásady studia čl. 7 odst. 6)
  sice chce české bibliografické údaje u každé BP a DP, šablona ale dává
  přednost metodickému pokynu. Převádíte-li už rozepsanou českou knihu, nastavte v
  `_quarto.yml` `lang: en`, `crossref: appendix-title: "Appendix"` (jinak bude
  na webu a ve Wordu „Příloha A“) a pro web anglický citační styl
  (`csl: _extensions/kdaiz/csl/iso690-author-date-en.csl` u `kdaiz-html`;
  EPUB a Word ho přepnou samy), vzor je v `en/_quarto.yml`. V `book:` přepište
  `title` na anglický název (web ho bere odtud) a nadpis „Literatura“
  přejmenujte na „References“.
- **Jiné jazyky:** šablona podporuje práce psané česky nebo anglicky. Práci
  psanou slovensky (SZŘ ČVUT čl. 16 odst. 4, Zásady studia FJFI čl. 7 odst. 3)
  založte jako českou (`lang: cs`): titulní list a prohlášení jsou podle MP V05
  čl. 11.2 a), c) česky. Do `title-cs` zapište slovenský název (titulní list
  uvádí název v jazyce práce), `abstract-cs` a `keywords-cs` ale pište česky
  (čl. 11.2 d)). Slovenský text celý obalte `::: {lang=sk}` … `:::`. Stejně
  označte úseky v jiném jazyce (`::: {lang=de}` … `:::`), slova v textu
  `[Gesamtkunstwerk]{lang=de}`. U calloutu dejte `::: {lang=en}` dovnitř,
  obrázek naopak celý obalte (`::: {lang=en}` kolem `![…](…){#fig-x}`); atribut
  `lang` přímo na calloutu nebo obrázku Quarto v PDF zahodí. Slova v rozsazích
  a výčtech (`\numrange{1}{2}` → „1 až 2“) jsou v jazyce odstavce; jazyky, pro
  které je siunitx nemá přeložená, dostanou slova jazyka práce.
  Pro jazyky psané jiným písmem než latinkou (ruština, řečtina…) nastavte
  v `_quarto.yml` písmo, které jejich znaky má, např. `mainfont: "Noto Serif"`;
  šablona na to při překladu upozorní.
- **Více vedoucích:** `supervisor` je jeden; spoluvedoucí a další konzultanty
  uveďte v `consultants`. Konzultanti jsou na stranách s abstraktem, na
  titulní list je MP V05 čl. 11.2 a) nedává. Pracoviště patří do `workplace`,
  ne ke jménu: tiskne se jen na české straně s abstraktem a titulní list
  s dlouhým jménem vedoucího by se nemusel vejít na jednu stranu; šablona na to
  upozorní. Má-li prohlášení více souborů, zapište je jako seznam jako
  u `assignment`.
- **Výzkumný úkol:** `type: vu`. Metodický pokyn ČVUT se na VÚ nevztahuje.
  Zadání VÚ v KOS není (odevzdává se na sekretariátu katedry): vložte ho, nebo
  údaj `assignment` smažte. Prohlášení o samostatném zpracování vyžadují
  Zásady studia FJFI (Bílá kniha, čl. 7 odst. 7) i u VÚ; KOS ho negeneruje,
  vložte vlastní podepsané prohlášení o samostatném zpracování a dodržení
  etických principů. Vzorem je Příloha 4 MP V05, včetně prohlášení o použití,
  nebo nepoužití nástrojů UI. Délky abstraktu a klíčových slov šablona hlásí
  jen jako doporučení.
- **Tisk:** `print: true` v `prace.yml` – oboustranná sazba, kapitoly na liché
  straně, vložené prázdné stránky bez čísla, vnitřní okraj 35 mm, černé odkazy
  a černé logo. Odevzdáváte-li i tištěnou verzi, musí být obsahově zcela shodná
  s PDF v KOS (MP V05 čl. 5.5 a 5.6 b)). Verze s `print: true` má kvůli
  vloženým prázdným stranám jiné číslování stran (obsah, „cit. na s.“), proto
  do KOS nahrajte totéž PDF, které tisknete.
- **MathML:** `mathml: true` přidá do PDF strukturu vzorců pro čtečky; překlad je pomalejší.

## Známá omezení

- **Přístupnost PDF:** PDF je tagované (PDF 2.0, struktura podle PDF/UA-2),
  ale shodu se standardem šablona nezaručuje, a proto ji ani nedeklaruje
  v metadatech. Vložená PDF z KOS (zadání, prohlášení) tagovaná nejsou.
  Anglické záznamy v literatuře české práce nemají v PDF vlastní jazyk.
  Kdo chce PDF ověřit, může v `_quarto.yml` u `kdaiz-pdf` dočasně nastavit
  `pdf-standard: ua-2` a nainstalovat veraPDF (`quarto install verapdf`);
  Quarto pak PDF při překladu zkontroluje. Chyby na stranách se zadáním
  a prohlášením pocházejí z PDF z KOS a opravit nejdou. Před překladem PDF
  k odevzdání volbu smažte: Quarto s ní zapíše deklaraci shody do metadat
  i tehdy, když kontrola selže.
- **Citace na webu** jsou ve stylu autor–rok (ISO 690). Web knihy zpracovává
  citace po stránkách, takže číselné odkazy by mezi stránkami nesouhlasily.
  EPUB a Word citují číselně jako PDF; liší se jen drobnosti: čísla v seznamu
  literatury jsou v hranatých závorkách, citace v textu (`@klic říká`) vypíše
  jen číslo bez autora a u více citací s upřesněním odděluje čárka, ne středník.
  Stránka s literaturou ve webové knize řadí záznamy bez ohledu na české „ch“.
- V rukopisu (manuscript) se na přílohy odkazuje s vlastním slovem:
  `příloha [-@sec-priloha-a]`.
- Tabulky, které notebook vypisuje jako Markdown, nejde do rukopisu vložit
  příkazem `embed`; grafy ano.
- U zdrojů v jiném jazyce, než je jazyk práce, biblatex-iso690 píše texty
  v jazyce zdroje (např. „cit. on p.“ u anglické knihy v české práci).
- Převod `\qty`, `\num`, `\numlist`, `\ce` apod. pro web a Word zvládá běžné
  jednotky a zápisy (náboje, řecká písmena, popisky šipek jako „→(β⁻)“);
  co nezná, šablona při překladu vypíše. `\complexnum` se nepřevádí.

## Pro správce šablony

- Rozšíření je v `_extensions/kdaiz/`; kopie v `en/` a `manuscript/` obnoví
  `tools/sync-extension.sh` (kontroluje to i CI).
- Testy: `python3 tests/run_tests.py` vyrenderuje varianty (cs/en, BP/DP/VÚ,
  tisk, MathML, vložená PDF místo dokumentů z KOS, chybné údaje, rukopis
  s výpočtem notebooku, HTML/EPUB/Word) a zkontroluje výsledné soubory.
  Rychlá kontrola: `--quick`. Kromě Quarta a TeX Live potřebují poppler-utils
  a Python s balíčky `pikepdf`, `jupyter`, `numpy` a `matplotlib`.
- `.quartoignore` určuje, co se při `quarto use template` nekopíruje.

## Licence

Kód šablony je pod licencí MIT, ukázkový obsah pod CC0, citační styly CSL pod
CC BY-SA 3.0. Logo ČVUT je chráněná značka a licence se na ně nevztahují.
Podrobnosti jsou v souboru [LICENSE](LICENSE).

---

## English summary

A Quarto template for bachelor's and master's theses and research projects at
the Department of Dosimetry and Application of Ionizing Radiation (KDAIZ),
FNSPE CTU in Prague, written in Czech or English, with references from Zotero
(Better BibTeX). The PDF for submission to KOS follows the CTU guideline
ČVUT_MP_2023_06_V05: a title page with exactly the items listed in art. 11.2 a)
(no consultants, no academic year), the KOS assignment and declaration, the
abstract pages (Czech and English; English only in a programme accredited in
English, art. 11.2 d)), ISO 690 references (biblatex-iso690). HTML, EPUB
and Word outputs are also produced.

- English thesis: `quarto use template vaclavstepan/kdaiz-zp-template-quarto/en`
- Fill in `prace.yml`: both the English and the Czech items in a programme
  accredited in Czech (the Czech abstract page is mandatory there); in a
  programme accredited in English set `programme-lang: en` and the Czech items
  and page are left out. Put the KOS documents into `documents/` (the English
  version of the declaration, as generated by KOS, not scans), then run
  `quarto render --to kdaiz-pdf`. Requires Quarto ≥ 1.11 and TeX Live 2025 or
  newer (LuaLaTeX).
- AI tools: mark every AI-generated part of the thesis where it appears (CTU
  guideline MP V05 art. 5.11). Using AI only to check grammar need not be
  stated in either the thesis or KOS (CTU Framework Rules for the Use of AI,
  art. 4.1); for any other use, select in the KOS declaration that you used AI
  tools (MP V05 art. 5.11 and Annex 4) and state tools used for rewording or
  for the outline, and what for, in `ai-statement` (Framework Rules, art. 4.1).
  The extent is set by your supervisor (MP V05 art. 5.12). Without an AI
  statement in the thesis it is presumed that you did not use AI tools (CTU
  guideline No. 2/2024 art. 6.4), so include one if you used them beyond a
  grammar check; it does not replace the KOS declaration.
- Lists of figures and tables: `lof: true`, `lot: true`.
