--[[
kdaiz.lua – filtr šablony závěrečné práce KDAIZ FJFI ČVUT v Praze

* připraví metadata `kdaiz:` pro titulní list a strany s abstrakty (PDF),
* zkontroluje povinné údaje a délky podle MP ČVUT V05 (jen při výstupu do PDF),
* vloží zástupné stránky za chybějící zadání a prohlášení,
* načte do babelu češtinu, angličtinu a jazyky odstavců s atributem lang,
* v rukopisu (manuscript) začne přílohy u první kapitoly s třídou .appendix,
* pro HTML, EPUB a Word převede \qty, \num, \unit, \ang a \ce na text.
]]

local function is_blocks(x)
  local t = pandoc.utils.type(x)
  return t == "Blocks" or (t == "List" and x[1] ~= nil and pandoc.utils.type(x[1]) == "Block")
end

-- text údaje; odstavce víceodstavcového textu odděluje mezerou
local str = function(x)
  if x == nil or x == false then return nil end
  local s
  if is_blocks(x) then
    local parts = {}
    for _, b in ipairs(x) do table.insert(parts, pandoc.utils.stringify(b)) end
    s = table.concat(parts, " ")
  else
    s = pandoc.utils.stringify(x)
  end
  if s == "" then return nil end
  return s
end

local is_latex = quarto.doc.is_format("latex")
-- web (ne EPUB): FORMAT je html, html5 …
local is_html = FORMAT:match("^html") ~= nil

local KNOWN = {
  "type", "title-cs", "title-en", "subtitle-cs", "subtitle-en", "author",
  "supervisor", "consultant", "consultants", "programme-cs", "programme-en",
  "specialisation-cs", "specialisation-en", "programme-lang", "year",
  "keywords-cs", "keywords-en", "abstract-cs", "abstract-en",
  "acknowledgements", "ai-statement", "assignment", "declaration",
  "print", "mathml", "final",
}
local known_set = {}
for _, k in ipairs(KNOWN) do known_set[k] = true end

-- hlášení v jazyce práce
local EN = false
local MAINLANG = "cs"
local function T(cs, en) return EN and en or cs end
local function warn(msg)
  quarto.log.warning("[kdaiz] " .. msg)
end
-- porušení MP ČVUT V05 u BP a DP: hlásí se hned a na konci souhrnně;
-- s final: true v prace.yml render zastaví
local MP_ISSUES = 0
local function mp_warn(msg)
  MP_ISSUES = MP_ISSUES + 1
  warn(msg)
end

local function ulen(s) return utf8.len(s) or #s end

local function file_exists(p)
  local f = io.open(p, "rb")
  if f then f:close() return true end
  return false
end

---------------------------------------------------------------------------
-- jazyky: jméno jazyka v babelu přesně tak, jak ho volí pandoc
---------------------------------------------------------------------------
local babel_tpl = pandoc.template.compile("$babel-lang$")
local babel_cache = {}
local function babelname(code)
  if babel_cache[code] == nil then
    local ok, out = pcall(pandoc.write,
      pandoc.Pandoc({}, pandoc.Meta({ lang = pandoc.MetaString(code) })), "latex",
      { template = babel_tpl })
    babel_cache[code] = ok and (out:gsub("%s+", "")) or ""
  end
  local b = babel_cache[code]
  if b == "" then return nil end
  return b
end

local function lang_of(meta)
  return str(meta.lang) or "cs"
end
local function lang2(lang) return lang:sub(1, 2):lower() end

-- první průchod: jazyk práce kvůli jazyku hlášení
local function detect_lang(meta)
  MAINLANG = lang_of(meta)
  EN = lang2(MAINLANG) == "en"
end

-- jazyky odstavců a úseků ::: {lang=xx} a [text]{lang=xx}
local used_langs = pandoc.List()
-- babel jazyky psané jiným písmem než latinkou (začátky jmen)
local NONLATIN = { "russian", "ukrainian", "belarusian", "bulgarian", "macedonian", "serbianc",
  "greek", "polytonicgreek", "ancientgreek", "hebrew", "arabic", "persian", "urdu", "hindi",
  "bengali", "marathi", "nepali", "sanskrit", "tamil", "telugu", "kannada", "malayalam",
  "thai", "lao", "khmer", "burmese", "georgian", "armenian", "amharic", "mongolian", "kazakh",
  "kyrgyz", "tajik", "tatar", "japanese", "chinese", "korean", "tibetan", "sinhala", "yiddish" }
local bad_langs = pandoc.List()
local lang_attr
-- slova rozsahu a výčtu („1 až 2“, „1, 2 a 3“) podle jazyka odstavce, jako je
-- tiskne siunitx v PDF; jazyk bez překladu dostane slova jazyka práce
local WORDS = { cs = { "až", "a" }, sk = { "až", "a" }, en = { "to", "and" },
  de = { "bis", "und" }, fr = { "à", "et" }, es = { "a", "y" }, it = { "a", "e", "da" },
  pl = { "do", "i" }, pt = { "a", "e" }, sl = { "do", "in" }, ca = { "a", "i" },
  nl = { false, "en" } } -- { rozsah, výčet, začátek rozsahu (it: „da 1 a 2“) }
local WORD = nil -- slova aktuálního odstavce (nil = jazyk práce)
local CONVERT = {} -- RawInline/RawBlock (definované níže)
local function lang_words(el)
  -- web, EPUB, Word: obsah odstavce převedeme se slovy v jeho jazyce
  local l = el.attributes.lang
  if not l then return nil end
  local saved = WORD
  WORD = WORDS[lang2(l)]
  el.content = el.content:walk({ traverse = "topdown", RawInline = CONVERT.RawInline,
    RawBlock = CONVERT.RawBlock, Div = lang_attr, Span = lang_attr })
  WORD = saved
  return el, false
end
function lang_attr(el)
  local l = el.attributes.lang
  if not l then return nil end
  if not is_latex then return lang_words(el) end
  local b = l ~= "" and babelname(l)
  if not b then
    if not bad_langs:includes(l) then bad_langs:insert(l) end
    el.attributes.lang = nil
    return el
  end
  if not used_langs:includes(b) then used_langs:insert(b) end
  if el.t == "Span" then return nil end -- pandoc: \foreignlanguage{…}{…}
  -- Odstavec: \selectlanguage ve skupině uvnitř Divu. Na rozdíl od prostředí
  -- otherlanguage, které by napsal pandoc, zapíše babel jazyk i do struktury
  -- tagovaného PDF (/Lang), takže ho čtečky přečtou správně. Div sám zůstává
  -- (id, třídy; Quarto z něj dělá callouty, plovoucí prostředí, podmíněný obsah).
  el.attributes.lang = nil
  el.content:insert(1, pandoc.RawBlock("latex", "\\begingroup\\selectlanguage{" .. b .. "}"))
  el.content:insert(pandoc.RawBlock("latex", "\\par\\endgroup"))
  return el
end

---------------------------------------------------------------------------
-- pomocné funkce pro údaje
---------------------------------------------------------------------------

-- relativní cesty v prace.yml jsou vůči kořeni projektu
local function resolve(path)
  if pandoc.path.is_absolute(path) then return file_exists(path) and path or nil end
  local dirs = {}
  if quarto.project and quarto.project.directory then
    table.insert(dirs, quarto.project.directory)
  end
  table.insert(dirs, pandoc.system.get_working_directory())
  if quarto.doc.input_file then
    table.insert(dirs, pandoc.path.directory(quarto.doc.input_file))
  end
  for _, d in ipairs(dirs) do
    local p = pandoc.path.join({ d, path })
    if file_exists(p) then return p end
  end
  return nil
end

local function raw(s) return pandoc.MetaInlines({ pandoc.RawInline("latex", s) }) end

local function as_list(v)
  if v == nil or v == false then return pandoc.List() end
  if pandoc.utils.type(v) == "List" then return v end
  return pandoc.List({ v })
end

-- osoba: "jméno" nebo {name, workplace}; bez jména se vynechá
local PERSON_KEYS = { name = true, workplace = true }
local function person(v, what)
  if v == nil or v == false then return nil end
  local t = pandoc.utils.type(v)
  local p = v
  if t == "table" then
    for key, _ in pairs(v) do
      if not PERSON_KEYS[key] and is_latex then
        warn(T("neznámý údaj „" .. key .. "“ u " .. what .. " (platné: name, workplace).",
          "unknown item \"" .. key .. "\" in " .. what .. " (valid: name, workplace)."))
      end
    end
    if not str(v.name) and next(v) ~= nil and is_latex then
      warn(T("u " .. what .. " chybí jméno (name), položku vynechávám.",
        "the name of " .. what .. " is missing (name); skipping the item."))
    end
  elseif t == "Inlines" or t == "string" or t == "number" or t == "Blocks" then
    p = { name = v }
  else
    if is_latex then
      warn(T("u " .. what .. " zadejte jméno jako text; položku vynechávám.",
        "give " .. what .. " as text; skipping the item."))
    end
    return nil
  end
  if not str(p.name) or pandoc.utils.type(p.name) == "boolean" then return nil end
  -- víceřádkový zápis (| nebo >) jako jeden řádek: v tabulce titulního listu nesmí být odstavec
  local out = {}
  for key, x in pairs(p) do
    if pandoc.utils.type(x) == "Blocks" then x = pandoc.MetaInlines(pandoc.utils.blocks_to_inlines(x)) end
    out[key] = x
  end
  return out
end

-- Text pro počítání délky (MP ČVUT V05 čl. 11.2 d)): stringify příkazy LaTeXu zahodí a vzorce
-- vrátí jako zdrojový kód, proto se každý příkaz počítá jako jeden znak (\gamma → γ) a závorky,
-- ^, _ a $ se nepočítají. Je to jen odhad, např. \qty{1,5}{\milli\gray} dá 6 znaků místo 7.
local function tex_approx(s)
  return (s:gsub("\\[%a@]+%*?", "x"):gsub("\\.", "x"):gsub("[{}%^_$]", ""))
end
local TEX_TO_TEXT = {
  RawInline = function(el)
    if el.format:match("tex") then return pandoc.Str(tex_approx(el.text)) end
  end,
  RawBlock = function(el)
    if el.format:match("tex") then return pandoc.Para({ pandoc.Str(tex_approx(el.text)) }) end
  end,
  Math = function(el) return pandoc.Str(tex_approx(el.text)) end,
}
local function plain(x)
  if x == nil or x == false then return nil end
  local ty = pandoc.utils.type(x)
  if ty == "Blocks" then
    x = pandoc.Blocks(x):walk(TEX_TO_TEXT)
  elseif ty == "Inlines" then
    x = pandoc.Inlines(x):walk(TEX_TO_TEXT)
  end
  return str(x)
end

local function is_blank(el) return el.t == "Space" or el.t == "SoftBreak" or el.t == "LineBreak" end

-- „slovo, slovo; slovo“ jako jeden řetězec: dělí se jen podle čárek a středníků v prostém textu,
-- takže příkaz LaTeXu, vzorec nebo horní index (\ce{^{137}Cs}, $\gamma$, ^137^Cs) zůstane celý
local function split_keywords(ils)
  local out, cur = pandoc.List(), pandoc.List()
  local function flush()
    while #cur > 0 and is_blank(cur[1]) do cur:remove(1) end
    while #cur > 0 and is_blank(cur[#cur]) do cur:remove(#cur) end
    if #cur > 0 then out:insert(pandoc.MetaInlines(cur)) end
    cur = pandoc.List()
  end
  for _, el in ipairs(ils) do
    if el.t == "Str" and el.text:find("[,;]") then
      local s = el.text
      while true do
        local i = s:find("[,;]")
        if not i then
          if s ~= "" then cur:insert(pandoc.Str(s)) end
          break
        end
        if i > 1 then cur:insert(pandoc.Str(s:sub(1, i - 1))) end
        flush()
        s = s:sub(i + 1)
      end
    else
      cur:insert(el)
    end
  end
  flush()
  return out
end

local function keywords(v)
  local out = pandoc.List()
  if v == nil or v == false then return out end
  local ty = pandoc.utils.type(v)
  if ty == "List" then
    for _, x in ipairs(v) do
      -- položku tvořenou jen příkazem LaTeXu (\ce{^{137}Cs}) stringify vrátí prázdnou, nesmí zmizet
      if plain(x) then out:insert(x) end
    end
  elseif ty == "Inlines" then
    out = split_keywords(v)
  elseif ty == "Blocks" then
    out = split_keywords(pandoc.utils.blocks_to_inlines(v, { pandoc.Space() }))
  else
    for part in (str(v) or ""):gmatch("[^,;]+") do
      part = part:gsub("^%s+", ""):gsub("%s+$", "")
      if part ~= "" then out:insert(pandoc.MetaInlines({ pandoc.Str(part) })) end
    end
  end
  return out
end

local function kw_string(list)
  local t = {}
  for _, x in ipairs(list) do table.insert(t, plain(x) or "") end
  local s = table.concat(t, ", ")
  if s == "" then return nil end
  return s
end

-- Cesta k PDF prošla markdownem: _x_ je kurzíva, -- pomlčka, *x* tučně…
-- Zkusíme původní zápis obnovit; použije se varianta, která na disku existuje.
local function path_candidates(v)
  local function rebuild(inls, emph)
    local out = {}
    for _, il in ipairs(inls) do
      local t = il.t
      if t == "Str" then
        table.insert(out, (il.text:gsub("—", "---"):gsub("–", "--"):gsub("…", "...")
          :gsub("‘", "'"):gsub("’", "'"):gsub("“", '"'):gsub("”", '"')))
      elseif t == "Space" then table.insert(out, " ")
      elseif t == "Code" or t == "RawInline" then table.insert(out, il.text)
      elseif t == "Emph" then table.insert(out, emph .. rebuild(il.content, emph) .. emph)
      elseif t == "Strong" then table.insert(out, emph .. emph .. rebuild(il.content, emph) .. emph .. emph)
      elseif t == "Subscript" then table.insert(out, "~" .. rebuild(il.content, emph) .. "~")
      elseif t == "Superscript" then table.insert(out, "^" .. rebuild(il.content, emph) .. "^")
      elseif t == "Strikeout" then table.insert(out, "~~" .. rebuild(il.content, emph) .. "~~")
      elseif t == "Quoted" then
        local q = il.quotetype == "SingleQuote" and "'" or '"'
        table.insert(out, q .. rebuild(il.content, emph) .. q)
      elseif il.content then table.insert(out, rebuild(il.content, emph))
      else table.insert(out, pandoc.utils.stringify(il)) end
    end
    return table.concat(out)
  end
  local c = pandoc.List()
  local function add(s) if s and s ~= "" and not c:includes(s) then c:insert(s) end end
  local t = pandoc.utils.type(v)
  if t == "Inlines" then
    add(rebuild(v, "_"))
    add(rebuild(v, "*"))
  end
  add(str(v))
  return c
end

-- PDF z KOS: {path = raw, display = text, missing = true?}
local function document(v, what_cs, what_en, typ)
  if v == nil or v == false then return nil end
  if v == true then
    if is_latex then
      (typ ~= "vu" and mp_warn or warn)(T(what_cs .. ": místo true zadejte cestu k souboru PDF, nebo údaj smažte.",
        what_en .. ": give the path to the PDF file instead of true, or delete the item."))
    end
    return nil
  end
  local cands = path_candidates(v)
  if #cands == 0 then return nil end
  local path, found
  for _, p in ipairs(cands) do
    found = resolve(p)
    if found then path = p break end
  end
  path = path or cands[1]
  local entry = { display = path }
  if found and path:find("[#%%{}\\]") then
    found = nil
    if is_latex then
      (typ ~= "vu" and mp_warn or warn)(T(what_cs .. ": název souboru „" .. path .. "“ obsahuje znak, který LaTeX nezpracuje "
        .. "(# % { } \\). Soubor přejmenujte.",
        what_en .. ": the file name \"" .. path .. "\" contains a character LaTeX cannot handle "
        .. "(# % { } \\). Please rename the file."))
    end
  elseif not found and is_latex then
    local src
    if typ ~= "vu" then
      src = T(" Před odevzdáním sem patří dokument stažený z KOS.",
        " Replace it with the document downloaded from KOS before submitting.")
    elseif what_en == "Assignment" then
      src = T(" U výzkumného úkolu sem patří jeho zadání (není v KOS, odevzdává se na sekretariátu "
        .. "katedry), nebo údaj smažte.",
        " For a research project, put its assignment here (it is not in KOS; it is submitted to the "
        .. "department secretariat), or delete the item.")
    else
      src = T(" Zásady studia FJFI (čl. 7 odst. 7) prohlášení vyžadují i u výzkumného úkolu; KOS ho "
        .. "negeneruje, vložte podepsané prohlášení.",
        " The FNSPE Study Rules (art. 7(7)) require the declaration for a research project too; KOS does "
        .. "not generate it, so insert the signed declaration.")
    end
    local hint = ""
    if pandoc.utils.type(v) == "Inlines" and #v > 1 then
      hint = T(" Obsahuje-li název znaky _ * ` nebo více mezer za sebou, zapište cestu do zpětných "
        .. "apostrofů a uvozovek: \"`dokumenty/název.pdf`\".",
        " If the name contains _ * ` or repeated spaces, write the path in backticks and quotes: "
        .. "\"`documents/name.pdf`\".")
    end
    (typ ~= "vu" and mp_warn or warn)(T(what_cs .. ": soubor „" .. path .. "“ nebyl nalezen, vkládám zástupnou stránku.",
      what_en .. ": file \"" .. path .. "\" not found, inserting a placeholder page.") .. src .. hint)
  end
  if found then
    -- LaTeX běží v adresáři dokumentu; cestu vůči kořeni projektu mu dáme celou
    local use = file_exists(path) and path or found
    entry.path = raw((use:gsub("\\", "/")))
  else
    entry.missing = true
  end
  return entry
end

---------------------------------------------------------------------------
-- kontroly podle MP ČVUT V05 (jen PDF)
---------------------------------------------------------------------------
-- art: článek pokynu, např. „MP ČVUT V05 čl. 11.2 d)“; recommend: jen doporučení
-- (výzkumný úkol, na který se MP nevztahuje, nebo anglický název)
local function check_len(name, s, min, max, art, recommend, plural)
  if not s then return end
  local has_cs, has_en = plural and " mají " or " má ", plural and " have " or " has "
  local n = ulen(s)
  local n_cs = n == 1 and " znak" or (n >= 2 and n <= 4) and " znaky" or " znaků"
  local n_en = n == 1 and " character" or " characters"
  local short = min and n < min
  if not short and not (max and n > max) then return end
  local lim = short and min or max
  if recommend then
    warn(T(name .. has_cs .. n .. n_cs .. "; doporučeno je " .. (short and "nejméně " or "nejvýše ") .. lim
      .. " (" .. art.rec_cs .. ").",
      name .. has_en .. n .. n_en .. "; " .. (short and "at least " or "at most ") .. lim
      .. " is recommended (" .. art.rec_en .. ")."))
  else
    mp_warn(T(name .. has_cs .. n .. n_cs .. ", " .. art.cs .. (short and " požaduje nejméně " or " povoluje nejvýše ")
      .. lim .. ".",
      name .. has_en .. n .. n_en .. "; " .. art.en .. (short and " requires at least " or " allows at most ")
      .. lim .. "."))
  end
end

local function check_unknown(k)
  for key, _ in pairs(k) do
    if not known_set[key] then
      warn(T("neznámý údaj „kdaiz." .. key .. "“ (překlep?). Platné údaje: ",
        "unknown item \"kdaiz." .. key .. "\" (a typo?). Valid items: ") .. table.concat(KNOWN, ", "))
    end
  end
end

local function validate(k, typ, isen, need_cs)
  -- české údaje jsou povinné, jen když se tiskne česká strana s abstraktem (need_cs)
  local required = need_cs and { "title-cs", "title-en", "author", "abstract-cs", "abstract-en",
    "programme-cs" } or { "title-en", "author", "abstract-en", "programme-en" }
  if need_cs and isen then table.insert(required, "programme-en") end
  local missing = {}
  local w = typ ~= "vu" and mp_warn or warn
  for _, key in ipairs(required) do
    if not str(k[key]) then
      missing[key] = true
      w(T("chybí povinný údaj „kdaiz." .. key .. "“.", "required item \"kdaiz." .. key .. "\" is missing."))
    end
  end
  if not isen and not str(k["programme-en"]) then
    -- česká práce: anglický název programu potřebuje jen anglická strana s abstraktem
    warn(T("chybí „kdaiz.programme-en“ (anglický název studijního programu podle KOS pro anglickou stranu "
      .. "s abstraktem).", "\"kdaiz.programme-en\" is missing (the English name of the study programme, "
      .. "as in KOS, for the English abstract page)."))
  end
  for _, key in ipairs(need_cs and { "keywords-cs", "keywords-en" } or { "keywords-en" }) do
    if not kw_string(k[key]) then
      missing[key] = true
      w(T("chybí povinný údaj „kdaiz." .. key .. "“.", "required item \"kdaiz." .. key .. "\" is missing."))
    end
  end
  if not k.supervisor then
    w(T("chybí povinný údaj „kdaiz.supervisor“ (jméno vedoucího práce).",
      "required item \"kdaiz.supervisor\" (the supervisor's name) is missing."))
  end
  -- specializace: buď v obou jazycích, nebo v žádném
  local scs, sen = str(k["specialisation-cs"]), str(k["specialisation-en"])
  if not need_cs then
    -- bez české strany s abstraktem stačí anglická specializace
    if scs and not sen then
      warn(T("je uvedena specializace česky, ale chybí „kdaiz.specialisation-en“ (titulní list a anglická "
        .. "strana s abstraktem).", "the Czech specialisation is given but \"kdaiz.specialisation-en\" is "
        .. "missing (title page and English abstract page)."))
    end
  elseif scs and not sen then
    warn(T("je uvedena specializace česky, ale chybí „kdaiz.specialisation-en“ (anglická strana s abstraktem"
      .. (isen and " a titulní list" or "") .. ").",
      "the Czech specialisation is given but \"kdaiz.specialisation-en\" is missing (English abstract page"
      .. (isen and " and title page" or "") .. ")."))
  elseif sen and not scs then
    warn(T("je uvedena specializace anglicky, ale chybí „kdaiz.specialisation-cs“ (česká strana s abstraktem"
      .. (isen and "" or " a titulní list") .. ").",
      "the English specialisation is given but \"kdaiz.specialisation-cs\" is missing (Czech abstract page"
      .. (isen and "" or " and title page") .. ")."))
  end
  if not scs and not sen and typ ~= "vu" then
    -- program Jaderné inženýrství má na KDAIZ vždy specializaci; ta patří na titulní list (čl. 11.2 a))
    local pcs, pen = (str(k["programme-cs"]) or ""):lower(), (str(k["programme-en"]) or ""):lower()
    if pcs:find("jaderné inženýrství", 1, true) or pen:find("nuclear engineering", 1, true) then
      mp_warn(T("chybí specializace (kdaiz.specialisation-cs a -en); program Jaderné inženýrství ji má "
        .. "a MP ČVUT V05 čl. 11.2 a) ji na titulním listu vyžaduje. Opište ji z KOS.",
        "the specialisation is missing (kdaiz.specialisation-cs and -en); the Nuclear Engineering "
        .. "programme has one and the CTU guideline MP V05 art. 11.2 a) requires it on the title page. "
        .. "Copy it from KOS."))
    end
  end
  -- podnázev: je-li uveden jen v druhém jazyce, titulní list (v jazyce práce) by ho neměl
  local sub_main, sub_other = str(k[isen and "subtitle-en" or "subtitle-cs"]), str(k[isen and "subtitle-cs" or "subtitle-en"])
  if sub_other and not sub_main then
    warn(T("podnázev je uveden jen " .. (isen and "česky" or "anglicky") .. "; titulní list ho neuvede, "
      .. "doplňte kdaiz." .. (isen and "subtitle-en" or "subtitle-cs") .. ".",
      "the subtitle is given in " .. (isen and "Czech" or "English") .. " only; the title page will not show it; "
      .. "add kdaiz." .. (isen and "subtitle-en" or "subtitle-cs") .. "."))
  end
  local vu = typ == "vu"
  local art_title = { cs = "MP ČVUT V05 čl. 3.2", en = "the CTU guideline MP V05 art. 3.2",
    rec_cs = "u BP a DP to vyžaduje MP ČVUT V05 čl. 3.2",
    rec_en = "required for theses by the CTU guideline MP V05 art. 3.2" }
  local art_title_en = { rec_cs = "stejně jako u českého názvu podle MP ČVUT V05 čl. 3.2",
    rec_en = "as for the Czech title under the CTU guideline MP V05 art. 3.2" }
  local art_abs = { cs = "MP ČVUT V05 čl. 11.2 d)", en = "the CTU guideline MP V05 art. 11.2 d)",
    rec_cs = "u BP a DP to vyžaduje MP ČVUT V05 čl. 11.2 d)",
    rec_en = "required for theses by the CTU guideline MP V05 art. 11.2 d)" }
  if need_cs and not missing["title-cs"] then
    check_len(T("Název práce (title-cs)", "The Czech title (title-cs)"), str(k["title-cs"]), nil, 180,
      art_title, vu)
  end
  if not missing["title-en"] then
    check_len(T("Anglický název (title-en)", "The title (title-en)"), str(k["title-en"]), nil, 180,
      art_title_en, true)
  end
  for _, x in ipairs({
    { "abstract-cs", T("Abstrakt (abstract-cs)", "The Czech abstract (abstract-cs)"), 150, 4000, plain },
    { "abstract-en", T("Anglický abstrakt (abstract-en)", "The abstract (abstract-en)"), 150, 4000, plain },
    { "keywords-cs", T("Klíčová slova (keywords-cs)", "The Czech keywords (keywords-cs)"), 20, 1000, kw_string, true },
    { "keywords-en", T("Anglická klíčová slova (keywords-en)", "The keywords (keywords-en)"), 30, 1000, kw_string, true },
  }) do
    if not missing[x[1]] and (need_cs or not x[1]:match("%-cs$")) then
      check_len(x[2], x[5](k[x[1]]), x[3], x[4], art_abs, vu, x[6])
    end
  end
  if typ == "vu" and #k.declaration == 0 then
    warn(T("u výzkumného úkolu chybí prohlášení o samostatném zpracování (kdaiz.declaration); Zásady studia "
      .. "FJFI čl. 7 odst. 7 ho vyžadují i u výzkumného úkolu.", "the declaration of independent work "
      .. "(kdaiz.declaration) is missing; the FNSPE Study Rules, art. 7(7), require it for a research project too."))
  end
  if typ ~= "vu" then
    if #k.assignment == 0 then
      mp_warn(T("chybí zadání práce (kdaiz.assignment), MP ČVUT V05 čl. 11.2 b).",
        "the thesis assignment (kdaiz.assignment) is missing; CTU guideline MP V05 art. 11.2 b)."))
    end
    if #k.declaration == 0 then
      mp_warn(T("chybí prohlášení o samostatném zpracování a použití nástrojů umělé inteligence vygenerované "
        .. "z KOS (kdaiz.declaration), MP ČVUT V05 čl. 11.2 c).",
        "the declaration of independent work and use of AI tools generated by KOS (kdaiz.declaration) is "
        .. "missing; CTU guideline MP V05 art. 11.2 c)."))
    end
  end
  return missing
end

---------------------------------------------------------------------------
-- metadata
---------------------------------------------------------------------------
local IS_BOOK = false
local BOOK_APX = false -- kniha má přílohy (book: appendices:)
local APPENDIX_TITLE = nil

local function prepare(meta)
  local lang = lang_of(meta)
  local isen = lang2(lang) == "en"
  local iscs = lang2(lang) == "cs"
  EN = isen
  IS_BOOK = meta.book ~= nil
  BOOK_APX = IS_BOOK and pandoc.utils.type(meta.book.appendices) == "List" and #meta.book.appendices > 0
  local had_title = meta.title ~= nil

  if is_latex and lang:sub(1, 2) ~= lang2(lang) then
    -- Quarto hledá texty šablony podle kódu jazyka včetně velikosti písmen
    assert(false, "\n[kdaiz] Kód jazyka zapište malými písmeny (lang: " .. lang2(lang) .. lang:sub(3)
      .. "), nastaveno je lang: " .. lang .. ".\n"
      .. "[kdaiz] Write the language code in lower case (lang: " .. lang2(lang) .. lang:sub(3)
      .. "); lang is " .. lang .. ".\n")
  end
  if is_latex and not (lang:match("^%l%l%l?$") or lang:match("^%l%l%l?%-[%w%-]+$")) then
    -- cs_CZ (zápis jazyka v systému) LaTeX nepřijme
    local fix = lang:gsub("_", "-")
    assert(false, "\n[kdaiz] Kód jazyka zapište jako lang: " .. lang2(lang) .. " nebo " .. fix
      .. " (se spojovníkem), nastaveno je lang: " .. lang .. ".\n"
      .. "[kdaiz] Write the language code as lang: " .. lang2(lang) .. " or " .. fix
      .. " (with a hyphen); lang is " .. lang .. ".\n")
  end
  if is_latex and not (isen or iscs) then
    -- Quarto nahrazuje error() pouhým výpisem; assert render opravdu zastaví
    assert(false, "\n[kdaiz] Šablona podporuje jen práce psané česky (lang: cs) nebo anglicky (lang: en), "
      .. "nastaveno je lang: " .. lang .. ". Úseky v jiném jazyce označte ::: {lang=…} … :::. "
      .. "Práce psaná slovensky: nastavte lang: cs (titulní list a prohlášení jsou podle MP ČVUT V05 "
      .. "čl. 11.2 a), c) česky), slovenský název zapište do title-cs, abstract-cs a keywords-cs pište "
      .. "česky (čl. 11.2 d)) a slovenský text označte ::: {lang=sk} … :::.\n"
      .. "[kdaiz] The template supports theses written in Czech (lang: cs) or English (lang: en) only; "
      .. "lang is " .. lang .. ". Mark passages in another language with ::: {lang=…} … :::. "
      .. "A thesis written in Slovak: set lang: cs (under the CTU guideline MP V05 art. 11.2 a), c) the "
      .. "title page and the declaration are in Czech); put the Slovak title in title-cs, write abstract-cs "
      .. "and keywords-cs in Czech (art. 11.2 d)) and mark the Slovak text with ::: {lang=sk} … :::.\n")
  end

  local k = meta.kdaiz or {}
  if pandoc.utils.type(k) ~= "table" then
    if is_latex then
      warn(T("kdaiz: má obsahovat odsazené údaje o práci (viz prace.yml), ne jedinou hodnotu.",
        "kdaiz: must hold the indented thesis details (see prace.yml), not a single value."))
    end
    k = {}
  end
  -- akademický rok: titulní list podle MP ČVUT V05 čl. 11.2 a) uvádí jen rok vytvoření
  if k["academic-year"] ~= nil then
    if is_latex then
      warn(T("kdaiz.academic-year se neuvádí: titulní list obsahuje podle MP ČVUT V05 čl. 11.2 a) "
        .. "jen rok vytvoření práce (kdaiz.year). Údaj vynechávám, smažte ho z prace.yml.",
        "kdaiz.academic-year is not used: under the CTU guideline MP V05 art. 11.2 a) the title page "
        .. "gives only the year the thesis was written (kdaiz.year). Ignoring it; delete it from prace.yml."))
    end
    k["academic-year"] = nil
  end
  if is_latex then check_unknown(k) end

  -- textové údaje: true/false, seznam ani skupina údajů se do PDF nehodí
  for _, key in ipairs({ "title-cs", "title-en", "subtitle-cs", "subtitle-en", "author",
    "programme-cs", "programme-en", "specialisation-cs", "specialisation-en", "programme-lang", "year",
    "abstract-cs", "abstract-en", "acknowledgements", "ai-statement" }) do
    local v = k[key]
    local t = pandoc.utils.type(v)
    if key == "author" and (t == "table" or t == "List") then
      -- zápis jako v Quartu: author: {name: …} nebo author: [- name: …]
      if t == "List" and #v > 1 and is_latex then
        warn(T("kdaiz.author má být jeden autor; použiji prvního.",
          "kdaiz.author must be a single author; using the first one."))
      end
      local first = t == "List" and v[1] or v
      if pandoc.utils.type(first) == "table" then first = first.name end
      v = first
      t = pandoc.utils.type(v)
      k[key] = v
    end
    if t == "boolean" or t == "table" or t == "List" then
      if is_latex and v ~= false then
        warn(T("kdaiz." .. key .. " má být text; údaj vynechávám.",
          "kdaiz." .. key .. " must be text; ignoring the item."))
      end
      k[key] = nil
    end
  end
  for _, key in ipairs({ "print", "mathml", "final" }) do
    if k[key] ~= nil and pandoc.utils.type(k[key]) ~= "boolean" and is_latex then
      warn(T("kdaiz." .. key .. " má být true, nebo false.", "kdaiz." .. key .. " must be true or false."))
    end
  end

  -- druh práce je povinný údaj titulního listu (MP ČVUT V05 čl. 11.2 a))
  if not str(k.type) and is_latex then
    mp_warn(T("chybí kdaiz.type (bp = bakalářská práce, dp = diplomová práce, vu = výzkumný úkol); "
      .. "druh práce je povinný údaj titulního listu (MP ČVUT V05 čl. 11.2 a)), použiji bp.",
      "kdaiz.type is missing (bp = bachelor's thesis, dp = master's thesis, vu = research project); "
      .. "the thesis type is required on the title page (CTU guideline MP V05 art. 11.2 a)); using bp."))
  end
  local typ = (str(k.type) or "bp"):lower()
  if typ ~= "bp" and typ ~= "dp" and typ ~= "vu" then
    -- špatný druh práce na titulním listu nesmí projít: render zastavíme
    assert(not is_latex, "\n[kdaiz] " .. T("kdaiz.type musí být bp, dp nebo vu (je „" .. typ
      .. "“); druh práce je povinný údaj titulního listu (MP ČVUT V05 čl. 11.2 a)).",
      "kdaiz.type must be bp, dp or vu (it is \"" .. typ
      .. "\"); the thesis type is required on the title page (CTU guideline MP V05 art. 11.2 a)).") .. "\n")
    typ = "bp"
  end
  meta["kdaiz-type-" .. typ] = true
  -- jazyk akreditace studijního programu (MP ČVUT V05 čl. 11.2 d)): v programu akreditovaném
  -- v češtině je abstrakt česky i anglicky, v programu akreditovaném v angličtině anglicky
  -- (a v jazyce práce, je-li jiný); česká strana s abstraktem se pak tiskne jen u práce psané česky
  local plang = (str(k["programme-lang"]) or "cs"):lower()
  if plang ~= "cs" and plang ~= "en" then
    if is_latex then
      warn(T("kdaiz.programme-lang (jazyk akreditace studijního programu) má být cs, nebo en (je „"
        .. plang .. "“); použiji cs.", "kdaiz.programme-lang (the language in which the study programme "
        .. "is accredited) must be cs or en (it is \"" .. plang .. "\"); using cs."))
    end
    plang = "cs"
  end
  local need_cs = plang == "cs" or not isen
  if need_cs then meta["kdaiz-abstract-cs"] = true end
  if isen then meta["kdaiz-lang-en"] = true end
  if k.print == true then meta["kdaiz-print"] = true end
  if k.mathml == true then meta["kdaiz-mathml"] = true end

  -- údaje v jazyce práce pro titulní list
  local sfx = isen and "-en" or "-cs"
  k.title = k["title" .. sfx]
  k.subtitle = k["subtitle" .. sfx]
  k.programme = k["programme" .. sfx]
  k.specialisation = k["specialisation" .. sfx]

  local what_sup = T("vedoucího práce (kdaiz.supervisor)", "the supervisor (kdaiz.supervisor)")
  local what_con = T("konzultanta (kdaiz.consultants)", "a consultant (kdaiz.consultants)")
  local sup = as_list(k.supervisor)
  if #sup > 1 and is_latex then
    warn(T("kdaiz.supervisor má být jeden vedoucí; další osoby uveďte mezi konzultanty (kdaiz.consultants).",
      "kdaiz.supervisor must be a single person; list further people as consultants (kdaiz.consultants)."))
  end
  k.supervisor = person(sup[1], what_sup)
  local cons = pandoc.List()
  for _, c in ipairs(as_list(k.consultants)) do
    local p = person(c, what_con)
    if p then cons:insert(p) end
  end
  for _, c in ipairs(as_list(k.consultant)) do
    local p = person(c, what_con)
    if p then cons:insert(p) end
  end
  k.consultants = #cons > 0 and cons or nil
  k.consultant = nil

  k["keywords-cs"] = keywords(k["keywords-cs"])
  k["keywords-en"] = keywords(k["keywords-en"])

  if not str(k.year) then
    if is_latex then
      warn(T("chybí rok vytvoření práce (kdaiz.year), použiji letošní rok.",
        "the year of the thesis (kdaiz.year) is missing; using the current year."))
    end
    k.year = os.date("%Y")
  elseif str(k.year):match("^%d%d%d%d%-%d%d%-%d%d$") then
    -- datum (2026-06-01): na titulní list patří jen rok
    local y = str(k.year):sub(1, 4)
    if is_latex then
      warn(T("kdaiz.year má být rok vytvoření práce; z data „" .. str(k.year) .. "“ beru jen rok " .. y .. ".",
        "kdaiz.year must be the year the thesis was written; taking only the year " .. y .. " from the date \""
        .. str(k.year) .. "\"."))
    end
    k.year = y
  elseif not str(k.year):match("^%d%d%d%d$") then
    -- např. akademický rok 2025/2026: rok nehádáme, na titulní list dáme viditelnou značku
    if is_latex then
      mp_warn(T("kdaiz.year má být rok vytvoření práce (MP ČVUT V05 čl. 11.2 a)), např. 2026, ne akademický "
        .. "rok (je „" .. str(k.year) .. "“); na titulní list dávám značku chybějícího údaje.",
        "kdaiz.year must be the year the thesis was written (CTU guideline MP V05 art. 11.2 a)), e.g. 2026, "
        .. "not an academic year (it is \"" .. str(k.year) .. "\"); the title page gets a missing-item mark."))
    end
    k.year = T("[chybí rok vytvoření, kdaiz.year]", "[year missing, kdaiz.year]")
  end
  -- vzorový rok zůstal nepřepsaný? (rok vytvoření se nekontroluje jinak než takto)
  local y_num, now = tonumber(str(k.year) or ""), tonumber(os.date("%Y"))
  if is_latex and y_num and y_num ~= now then
    warn(T("kdaiz.year je " .. y_num .. ", letos je " .. now .. "; na titulní list patří rok vytvoření práce "
      .. "(MP ČVUT V05 čl. 11.2 a)), zkontrolujte ho.", "kdaiz.year is " .. y_num .. " but this year is " .. now
      .. "; the title page must give the year the thesis was written (CTU guideline MP V05 art. 11.2 a)); "
      .. "please check it."))
  end

  if is_latex then
    local docs = pandoc.List()
    for _, a in ipairs(as_list(k.assignment)) do
      local d = document(a, "Zadání", "Assignment", typ)
      if d then docs:insert(d) end
    end
    k.assignment = docs
    local decl = pandoc.List()
    for _, a in ipairs(as_list(k.declaration)) do
      local d = document(a, "Prohlášení", "Declaration", typ)
      if d then decl:insert(d) end
    end
    k.declaration = decl
    local missing = validate(k, typ, isen, need_cs)
    -- chybějící povinný údaj titulního listu či strany s abstraktem: viditelná značka v PDF,
    -- aby mezera nezůstala nepovšimnuta (varování je i v logu)
    local function mark(key)
      return pandoc.MetaInlines(pandoc.Inlines(T("[chybí kdaiz." .. key .. "]", "[missing kdaiz." .. key .. "]")))
    end
    for _, key in ipairs({ "title-cs", "title-en", "author", "programme-cs", "programme-en",
      "abstract-cs", "abstract-en" }) do
      if missing[key] then k[key] = mark(key) end
    end
    for _, key in ipairs({ "keywords-cs", "keywords-en" }) do
      if missing[key] then k[key] = pandoc.List({ mark(key) }) end
    end
    if not k.supervisor then k.supervisor = { name = mark("supervisor") } end
    -- specializace uvedená jen v druhém jazyce: titulní list by řádek tiše vynechal
    local s_main, s_other = "specialisation" .. sfx, isen and "specialisation-cs" or "specialisation-en"
    if str(k[s_other]) and not str(k[s_main]) then k[s_main] = mark(s_main) end
    k.title = k["title" .. sfx]
    k.programme = k["programme" .. sfx]
    k.specialisation = k["specialisation" .. sfx]
    -- titulní list musí zůstat na jedné straně; hrubý odhad výšky podle délky
    -- údajů (pt): řádky názvu, podnázvu a tabulky s autorem, vedoucím…
    local function lines(v, cpl)
      local x = str(v)
      return x and math.max(1, math.ceil(ulen(x) / cpl)) or 0
    end
    local h = 17.3 * lines(k.title, 57)
    if str(k.subtitle) then h = h + 14.5 * lines(k.subtitle, 75) + 5.7 end
    -- tabulka: autor, vedoucí, program, specializace a rok (konzultanti na titulním listu nejsou)
    local rows = math.max(1, lines(k.author, 47)) + math.max(1, lines(k.supervisor and k.supervisor.name, 47))
      + lines(k.programme, 47) + lines(k.specialisation, 47) + 1
    if h + 14.5 * rows > 328 then
      warn(T("titulní list se nejspíš nevejde na jednu stranu (velmi dlouhý název či podnázev nebo "
        .. "dlouhé údaje v tabulce). Zkontrolujte první stranu PDF; pracoviště vedoucího patří do "
        .. "workplace (tiskne se jen na české straně s abstraktem), ne ke jménu.",
        "the title page will probably not fit on one page (a very long title or subtitle, or long "
        .. "entries in the table). Check the first page of the PDF; put the supervisor's affiliation "
        .. "in workplace (printed on the Czech abstract page only), not in the name."))
    end
    if #docs == 0 then k.assignment = nil end
    if #decl == 0 then k.declaration = nil end
    -- souhrn: PDF zatím nesplňuje MP; s final: true se render zastaví
    if MP_ISSUES > 0 then
      local msg = T("PDF zatím nesplňuje MP ČVUT V05 (počet nedostatků: " .. MP_ISSUES .. ", viz hlášení "
        .. "výše); před odevzdáním do KOS je opravte.",
        "the PDF does not meet the CTU guideline MP V05 yet (issues: " .. MP_ISSUES .. ", see the messages "
        .. "above); fix them before submitting to KOS.")
      assert(k.final ~= true, "\n[kdaiz] " .. msg .. T(" Render zastavila volba final: true v prace.yml.",
        " The render was stopped by final: true in prace.yml.") .. "\n")
      warn(msg .. T(" Před odevzdáním nastavte v prace.yml final: true, render se pak při takovém "
        .. "nedostatku zastaví.", " Before submitting, set final: true in prace.yml; the render then stops "
        .. "on such an issue."))
    end

    -- babel: hlavní jazyk volí pandoc z lang; vždy načteme češtinu a angličtinu
    -- (strany s abstrakty) a jazyky odstavců a úseků s atributem lang
    local main = babelname(lang) or (isen and "english" or "czech")
    local others = pandoc.List()
    for _, b in ipairs({ "czech", "english" }) do
      if b ~= main and not others:includes(b) then others:insert(b) end
    end
    for _, b in ipairs(used_langs) do
      if b ~= main and not others:includes(b) then others:insert(b) end
    end
    -- čeština a angličtina se načtou ze souborů .ldf (babel-czech, babel-english); ostatní jazyky
    -- úseků z vlastních souborů .ini babelu (\babelprovide), protože balíček babel-<jazyk> v čistém
    -- TinyTeX chybí a Quarto ho samo nedoinstaluje (hledá např. russian.ldf, balíček má russianb.ldf)
    local ol, prov = pandoc.MetaList({}), pandoc.MetaList({})
    local all = pandoc.MetaList({ pandoc.MetaString(main) })
    for _, b in ipairs(others) do
      if b == "czech" or b == "english" then
        ol:insert(pandoc.MetaString(b))
      else
        prov:insert(pandoc.MetaString(b))
      end
      -- popisky „Obr.“: jen jazyky, které babel zná pod tímto jménem
      if b ~= "polytonicgreek" then all:insert(pandoc.MetaString(b)) end
    end
    meta["babel-otherlangs"] = ol
    meta["kdaiz-babel-provide"] = prov
    meta["kdaiz-babel-langs"] = all
    -- jazyky v jiném písmu než latinka: výchozí písmo šablony jejich znaky nemá
    local nonlatin = pandoc.List()
    for _, b in ipairs(used_langs) do
      for _, pre in ipairs(NONLATIN) do
        if b:sub(1, #pre) == pre and not nonlatin:includes(b) then nonlatin:insert(b) end
      end
    end
    if #nonlatin > 0 and not (meta.mainfont or meta.mainfontfallback) then
      warn(T("jazyk " .. table.concat(nonlatin, ", ") .. " se píše jiným písmem než latinkou; "
        .. "výchozí písmo šablony jeho znaky neobsahuje. Nastavte v _quarto.yml písmo, které je má "
        .. "(např. mainfont), jinak budou v PDF chybět.",
        "language " .. table.concat(nonlatin, ", ") .. " is not written in Latin script; "
        .. "the template's default font lacks its characters. Set a font that has them in _quarto.yml "
        .. "(e.g. mainfont), otherwise they will be missing from the PDF."))
    end
    if #bad_langs > 0 then
      warn(T("neznámý jazyk v atributu lang: " .. table.concat(bad_langs, ", ")
        .. " (použijte kód jako cs, en, de, sk); text zůstane v jazyce práce.",
        "unknown language in a lang attribute: " .. table.concat(bad_langs, ", ")
        .. " (use a code such as cs, en, de, sk); the text stays in the thesis language."))
    end

    -- logo: barevné, v tiskové verzi černé
    local logo = (k.print == true and str(meta["kdaiz-logo-print"])) or str(meta["kdaiz-logo"])
    if logo then meta["kdaiz-logo"] = raw(logo) end
    -- tisková verze: oboustranně, vazební okraj
    if k.print == true then
      local co = as_list(meta.classoption)
      co:insert(pandoc.MetaString("twoside"))
      co:insert(pandoc.MetaString("openright"))
      meta.classoption = co
      meta.geometry = pandoc.MetaList({
        pandoc.MetaString("a4paper"), pandoc.MetaString("inner=35mm"),
        pandoc.MetaString("outer=25mm"), pandoc.MetaString("top=30mm"),
        pandoc.MetaString("bottom=30mm") })
    end
    -- číselné citace v hranatých závorkách [1] jako v LaTeXové šabloně KDAIZ;
    -- styl autor–rok (biblio-style: iso-authoryear) má mít závorky kulaté
    local bs = str(meta["biblio-style"]) or ""
    local cm = PANDOC_WRITER_OPTIONS and PANDOC_WRITER_OPTIONS.cite_method
    if cm == "natbib" and bs:match("^iso%-") then
      -- styly iso-… jsou pro biblatex; natbib (BibTeX) potřebuje soubor .bst
      warn(T("cite-method: natbib nepoužívá styly ČSN ISO 690 (biblatex-iso690); "
        .. "použiji unsrtnat (BibTeX nečte pole date, soubor .bib je pak třeba exportovat "
        .. "jako Better BibTeX). Doporučený je výchozí biblatex.",
        "cite-method: natbib cannot use the ISO 690 styles (biblatex-iso690); "
        .. "using unsrtnat (BibTeX ignores the date field, so export the .bib file as "
        .. "Better BibTeX). The default biblatex is recommended."))
      meta["biblio-style"] = pandoc.MetaString("unsrtnat")
      bs = "unsrtnat"
      -- číselné citace [1, 2] jako v šabloně (natbib jinak píše autory)
      if meta.natbiboptions == nil then
        meta.natbiboptions = pandoc.MetaString("numbers,square,sort")
      end
    end
    if bs:match("numeric") and cm == "biblatex" then
      local opts = meta.biblatexoptions
      if pandoc.utils.type(opts) ~= "List" then
        opts = pandoc.MetaList(opts and { opts } or {})
      end
      opts:insert(pandoc.MetaString("autocite=plain"))
      meta.biblatexoptions = opts
      meta["kdaiz-numeric"] = true
    end
    meta.subject = meta.subject or pandoc.MetaString(
      (typ == "dp" and (isen and "Master’s thesis" or "Diplomová práce"))
      or (typ == "vu" and (isen and "Research project" or "Výzkumný úkol"))
      or (isen and "Bachelor’s thesis" or "Bakalářská práce"))
  else
    k.assignment = nil
    k.declaration = nil
    -- samotná práce (ne kniha ani notebook s vlastním názvem):
    -- abstrakt, rok a klíčová slova do záhlaví HTML/Wordu
    if not IS_BOOK and not had_title then
      if meta.abstract == nil and k["abstract" .. sfx] then meta.abstract = k["abstract" .. sfx] end
      if meta.date == nil then meta.date = k.year end
      if meta.keywords == nil then meta.keywords = k["keywords" .. sfx] end
    end
    APPENDIX_TITLE = meta.crossref and str(meta.crossref["appendix-title"])
  end

  -- anglická práce: anglická varianta citačního stylu šablony (citeproc běží
  -- až po tomto filtru; v PDF jen s cite-method: citeproc); vlastní styl zůstává
  local csl = str(meta.csl)
  if isen and csl and csl:match("iso690%-[%w%-]+%-cs%.csl$") then
    local en = csl:gsub("%-cs%.csl$", "-en.csl")
    if file_exists(en) then meta.csl = pandoc.MetaString(en) end
  end

  -- název a autor: v PDF, EPUB a Wordu vždy z kdaiz (metadata souboru),
  -- na webu jen tam, kde nejsou uvedené jinak (kniha má book.title)
  local own = not is_html
  if k.title and (own or not had_title) then
    meta.title = k.title
    meta.subtitle = k.subtitle
    -- Quarto už mohl titulek stránky odvodit z názvu souboru
    if is_html and not IS_BOOK and not had_title then meta.pagetitle = str(k.title) end
  end
  if k.author and (own or meta.author == nil) then meta.author = k.author end
  if is_latex and meta.keywords == nil then meta.keywords = k["keywords" .. sfx] end

  meta.kdaiz = k
  return meta
end

---------------------------------------------------------------------------
-- siunitx a mhchem pro výstupy bez LaTeXu (HTML, EPUB, Word)
---------------------------------------------------------------------------
local NBSP = "\u{00A0}"
local NNBSP = "\u{202F}"   -- úzká nezlomitelná mezera (siunitx: \,)
local SUP = { ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴", ["5"] = "⁵",
  ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹", ["-"] = "⁻", ["+"] = "⁺",
  ["n"] = "ⁿ", ["m"] = "ᵐ", ["("] = "⁽", [")"] = "⁾" }
local SUB = { ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄", ["5"] = "₅",
  ["6"] = "₆", ["7"] = "₇", ["8"] = "₈", ["9"] = "₉", ["-"] = "₋", ["+"] = "₊",
  a = "ₐ", e = "ₑ", o = "ₒ", x = "ₓ", h = "ₕ", k = "ₖ", l = "ₗ", m = "ₘ", n = "ₙ", p = "ₚ",
  s = "ₛ", t = "ₜ", i = "ᵢ", j = "ⱼ", r = "ᵣ", u = "ᵤ", v = "ᵥ" }
local function map(s, t)
  return (s:gsub("−", "-"):gsub("[%w%+%-%(%)]", function(c) return t[c] or c end))
end

local PREFIX = { quecto = "q", ronto = "r", yocto = "y", zepto = "z", atto = "a", femto = "f",
  pico = "p", nano = "n", micro = "µ", milli = "m", centi = "c", deci = "d", deca = "da",
  deka = "da", hecto = "h", kilo = "k", mega = "M", giga = "G", tera = "T", peta = "P",
  exa = "E", zetta = "Z", yotta = "Y" }
local UNIT = { gray = "Gy", sievert = "Sv", becquerel = "Bq", curie = "Ci", electronvolt = "eV",
  metre = "m", meter = "m", second = "s", minute = "min", hour = "h", day = "d", year = "a",
  gram = "g", kilogram = "kg", litre = "L", liter = "L", joule = "J", watt = "W", volt = "V",
  ampere = "A", coulomb = "C", kelvin = "K", degreeCelsius = "°C", celsius = "°C", mole = "mol",
  hertz = "Hz", pascal = "Pa", newton = "N", tesla = "T", ohm = "Ω", barn = "b", rad = "rad",
  percent = "%", dalton = "Da", angstrom = "Å", degree = "°", arcminute = "′", arcsecond = "″",
  farad = "F", henry = "H", lumen = "lm", lux = "lx", candela = "cd", gauss = "G",
  roentgen = "R", rem = "rem", tonne = "t", bar = "bar", hectare = "ha", neper = "Np",
  bel = "B", decibel = "dB", radian = "rad", steradian = "sr", siemens = "S", weber = "Wb",
  katal = "kat", astronomicalunit = "au", atomicmassunit = "u", bohr = "a₀", hartree = "Eₕ",
  clight = "c", electronmass = "mₑ", elementarycharge = "e", planckbar = "ℏ" }

local unknown_units = pandoc.List()
local function note_unknown(name)
  if not unknown_units:includes(name) then unknown_units:insert(name) end
end

local function arg(s, pos)
  -- vrátí obsah {…} od pozice pos (vyvážené závorky) a pozici za ním
  while s:sub(pos, pos):match("%s") do pos = pos + 1 end
  if s:sub(pos, pos) ~= "{" then return nil, pos end
  local depth, i = 0, pos
  while i <= #s do
    local c = s:sub(i, i)
    if c == "{" then depth = depth + 1
    elseif c == "}" then
      depth = depth - 1
      if depth == 0 then return s:sub(pos + 1, i - 1), i + 1 end
    end
    i = i + 1
  end
  return nil, pos
end

local function unit_text(u)
  -- jednotky si pamatují základ a exponent zvlášť, takže \per\second\squared = s⁻²
  local units = {}
  local prefix, power, per, glue = "", nil, false, false
  local function push(s)
    table.insert(units, { s = prefix .. s, e = power, neg = per, glue = glue })
    prefix, power, per, glue = "", nil, false, false
  end
  local function raise(e)
    if #units > 0 then units[#units].e = e end
  end
  local i = 1
  while i <= #u do
    local c = u:sub(i, i)
    local name = u:match("^\\(%a+)", i)
    if name then
      i = i + #name + 1
      if PREFIX[name] then prefix = prefix .. PREFIX[name]
      elseif name == "per" then per = true
      elseif name == "square" then power = "2"
      elseif name == "cubic" then power = "3"
      elseif name == "squared" then raise("2")
      elseif name == "cubed" then raise("3")
      elseif name == "tothe" or name == "raiseto" then
        local e
        e, i = arg(u, i)
        if e then
          if name == "tothe" then raise(e) else power = e end
        end
      elseif name == "of" then
        local e
        e, i = arg(u, i)
        if e and #units > 0 then
          -- siunitx: m_x (dolní index); znaky bez dolního indexu v Unicode v závorce
          local sub = map(e, SUB)
          units[#units].s = units[#units].s .. (sub:find("[%w%s\\{}]") and "(" .. e .. ")" or sub)
        end
      elseif UNIT[name] then push(UNIT[name])
      else
        note_unknown("\\" .. name)
        push(name)
      end
    elseif c == "\\" then
      local sym = u:sub(i + 1, i + 1)
      i = i + 2
      if sym == "%" then push("%") end
    elseif c == "^" then
      local e, j = arg(u, i + 1)
      if e then i = j else e = u:match("^[%d%-%+%.]+", i + 1) or ""; i = i + 1 + #e end
      raise(e)
    elseif c:match("[%s%.~{}]") then
      i = i + 1
    elseif c == "/" then
      glue, per, i = true, false, i + 1 -- kg.m^2/s: lomítko bez mezery
      table.insert(units, { s = "/", glue = true })
    else
      local lit = u:match("^[^\\%s%.~{}%^/]+", i)
      i = i + #lit
      push(lit)
    end
  end
  local out = ""
  for k, x in ipairs(units) do
    local e = x.e
    if x.neg then
      e = e and e:gsub("^%s+", "") or "1"
      e = e:sub(1, 1) == "-" and e:sub(2) or "-" .. e
    end
    local t = x.s
    if e then t = t .. map((e:gsub("%.", EN and "." or ",")), SUP) end
    out = out .. ((k > 1 and not x.glue) and NNBSP or "") .. t
  end
  return out
end

-- číslo podle jazyka práce: desetinná čárka, skupiny po třech, ±, exponent
local function group3(d, from_left)
  if #d < 5 then return d end
  if from_left then
    return (d:gsub("(%d%d%d)", "%1" .. NNBSP):gsub(NNBSP .. "$", ""))
  end
  local r = d:reverse():gsub("(%d%d%d)", "%1" .. NNBSP:reverse()):reverse()
  return (r:gsub("^" .. NNBSP, ""))
end
local function ten(exp)
  -- 10⁵; nuly na začátku exponentu (e-04) siunitx vynechává
  return "10" .. map((exp:gsub("^%+", ""):gsub("^(%-?)0+(%d)", "%1%2")), SUP)
end
local function num_text(n)
  n = n:gsub("^%s+", ""):gsub("%s+$", "")
  local dec = EN and "." or ","
  local function one(x)
    x = x:gsub("%s+", "")
    -- exponent zvlášť: 1.23(4)e5 → 1,23(4) × 10⁵, e-04 → 10⁻⁴
    local mant, exp = x:match("^(.-)[eE]([%+%-]?%d+)$")
    if mant then
      if mant == "" or mant == "+" or mant == "-" then
        return (mant == "-" and "−" or "") .. ten(exp)
      end
      return one(mant) .. NBSP .. "×" .. NBSP .. ten(exp)
    end
    -- zkrácená nejistota 1.5(1)
    local base, unc = x:match("^(.-)(%([%d%.,]+%))$")
    if base and base ~= "" then return one(base) .. (unc:gsub("[%.,]", dec)) end
    local sign, int, frac = x:match("^([%+%-]?)(%d*)[%.,]?(%d*)$")
    if not sign or (int == "" and frac == "") then return x end
    if int == "" then int = "0" end
    local s = sign:gsub("%-", "−") .. group3(int, false)
    if frac ~= "" then s = s .. dec .. group3(frac, true) end
    return s
  end
  local a, b = n:match("^(.-)%s*\\pm%s*(.-)$")
  if a then
    -- exponent za nejistotou platí pro celé číslo: (1,5 ± 0,2) × 10³
    local bb, exp = b:gsub("%s+", ""):match("^(.-)[eE]([%+%-]?%d+)$")
    if bb and bb ~= "" then
      return "(" .. one(a) .. NBSP .. "±" .. NBSP .. one(bb) .. ")" .. NBSP .. "×" .. NBSP .. ten(exp), false
    end
    return one(a) .. NBSP .. "±" .. NBSP .. one(b), true
  end
  return one(n), false
end

local function qty_text(num, u)
  local n, pm = num_text(num)
  if pm then n = "(" .. n .. ")" end
  local ut = unit_text(u)
  if ut == "" then return n end
  -- stupně a úhlové minuty a vteřiny bez mezery (90°), jako siunitx
  if ut == "°" or ut == "′" or ut == "″" then return n .. ut end
  return n .. NBSP .. ut
end

-- slova „až“, „a“ podle jazyka odstavce (::: {lang=en} v české práci → „to“, „and“),
-- desetinná čárka podle jazyka práce jako v PDF
local function range_word() return NBSP .. (WORD and WORD[1] or (EN and "to" or "až")) .. NBSP end
local function range_open() return WORD and WORD[3] and (WORD[3] .. " ") or "" end

-- výčet podle siunitx: „1, 2 a 3“ / „1, 2 and 3“
local function list_text(items)
  local word = " " .. (WORD and WORD[2] or (EN and "and" or "a")) .. " "
  if #items <= 2 then return table.concat(items, word) end
  return table.concat(items, ", ", 1, #items - 1) .. word .. items[#items]
end
local function split(s, sep)
  local out = {}
  for x in (s .. sep):gmatch("(.-)" .. sep) do
    if x:match("%S") then table.insert(out, x) end
  end
  return out
end

local function ang_text(a)
  local d, m, s = a:match("^([^;]*);?([^;]*);?([^;]*)$")
  local out = ""
  if d and d ~= "" then out = out .. num_text(d) .. "°" end
  if m and m ~= "" then out = out .. num_text(m) .. "′" end
  if s and s ~= "" then out = out .. num_text(s) .. "″" end
  return out
end

local GREEK = { alpha = "α", beta = "β", gamma = "γ", delta = "δ", epsilon = "ε", varepsilon = "ε",
  zeta = "ζ", eta = "η", theta = "θ", iota = "ι", kappa = "κ", lambda = "λ", mu = "μ", nu = "ν",
  xi = "ξ", pi = "π", rho = "ρ", sigma = "σ", tau = "τ", upsilon = "υ", phi = "φ", varphi = "φ",
  chi = "χ", psi = "ψ", omega = "ω", Gamma = "Γ", Delta = "Δ", Theta = "Θ", Lambda = "Λ",
  Xi = "Ξ", Pi = "Π", Sigma = "Σ", Phi = "Φ", Psi = "Ψ", Omega = "Ω" }
local ARROWS = { "⇌", "⇄", "→", "←" }
local unknown_chem = pandoc.List()

local function chem_text(s)
  s = s:gsub("\\(%a+)", function(n) return GREEK[n] end)
  s = s:gsub("\\bar{([^}]*)}", "%1\u{0304}")
  s = s:gsub("%^%*", "\1") -- excitovaný stav ²³⁶U^* (hvězdička, ne tečka adice)
  s = s:gsub("%^{([^}]*)}", function(e) return map(e, SUP) end)
  s = s:gsub("%^([%d%+%-]+)", function(e) return map(e, SUP) end)
  s = s:gsub("_{([^}]*)}", function(e) return map(e, SUB) end)
  s = s:gsub("_(%d+)", function(e) return map(e, SUB) end)
  s = s:gsub("_(%l)", function(e) return map(e, SUB) end)
  -- náboj bez stříšky: Na+, Cl-, OH-, NH4+, HCO3-, β-, Na+(aq); číslice před
  -- znaménkem je jako v mhchem dolní index (NH₄⁺)
  s = s:gsub("(%S+)", function(tok)
    if tok:find("[<>]") or not tok:match("^[%a%(%[\128-\255]") then return nil end
    local base, sign, state = tok:match("^(.-)([%+%-])(%(%a%a?%))$")
    if not base then base, sign = tok:match("^(.-)([%+%-])$") end
    if base and base ~= "" and not base:match("[%+%-]$") then
      return base .. map(sign, SUP) .. (state or "")
    end
  end)
  s = s:gsub("(%a)(%d+)", function(a, d) return a .. map(d, SUB) end)
  s = s:gsub("%)(%d+)", function(d) return ")" .. map(d, SUB) end)
  s = s:gsub("<=>", "⇌"):gsub("<%->", "⇄"):gsub("%->", "→"):gsub("<%-", "←")
  for _, a in ipairs(ARROWS) do -- popisky šipek ->[nad][pod]
    s = s:gsub(a .. "%[([^%]]*)%]%[([^%]]*)%]", a .. "(%1; %2)")
    s = s:gsub(a .. "%[([^%]]*)%]", a .. "(%1)")
  end
  s = s:gsub("%s*%*%s*", "⋅"):gsub("\1", "*")
  for n in s:gmatch("\\%a+") do
    if not unknown_chem:includes(n) then unknown_chem:insert(n) end
  end
  return s
end

local SIUNITX = { qty = true, SI = true, num = true, unit = true, si = true, ce = true, ang = true,
  qtyrange = true, SIrange = true, numrange = true, numlist = true, qtylist = true, SIlist = true,
  numproduct = true, qtyproduct = true, complexnum = true, complexqty = true, tablenum = true,
  pu = true }
local unconverted = pandoc.List()
local malformed = pandoc.List()
local NO_CONVERTER = { complexnum = true, complexqty = true }
-- chybný zápis (chybí argument nebo závorka): pandoc vezme jako jeden blok LaTeXu
-- i text za ním, na webu a ve Wordu by tiše zmizel
local swallowed = pandoc.List()
local function note_swallowed(text)
  local cmd = text:match("^%s*\\(%a+)")
  if cmd and SIUNITX[cmd] and (text:find("\n%s*\n") or ulen(text) > 120) then
    local snippet = text:gsub("%s+", " "):sub(1, 50)
    if not swallowed:includes(snippet) then swallowed:insert(snippet) end
  end
end

-- převede jeden příkaz na začátku textu; vrátí text a zbytek
local function convert_raw(text)
  local cmd, rest = text:match("^%s*\\(%a+)%s*(.*)$")
  if not cmd then return nil end
  local s = rest
  local p = 1
  if s:sub(1, 1) == "[" then p = (s:find("]", 1, true) or 0) + 1 end -- volby [..]
  local a, b, c
  if cmd == "qty" or cmd == "SI" then
    a, p = arg(s, p); b, p = arg(s, p)
    if a and b then return qty_text(a, b), s:sub(p) end
  elseif cmd == "num" or cmd == "tablenum" then
    a, p = arg(s, p)
    if a then return (num_text(a)), s:sub(p) end
  elseif cmd == "unit" or cmd == "si" then
    a, p = arg(s, p)
    if a then return unit_text(a), s:sub(p) end
  elseif cmd == "ang" then
    a, p = arg(s, p)
    if a then return ang_text(a), s:sub(p) end
  elseif cmd == "numrange" then
    a, p = arg(s, p); b, p = arg(s, p)
    if a and b then return range_open() .. (num_text(a)) .. range_word() .. (num_text(b)), s:sub(p) end
  elseif cmd == "qtyrange" or cmd == "SIrange" then
    a, p = arg(s, p); b, p = arg(s, p); c, p = arg(s, p)
    if a and b and c then return range_open() .. qty_text(a, c) .. range_word() .. qty_text(b, c), s:sub(p) end
  elseif cmd == "numlist" then
    a, p = arg(s, p)
    if a then
      local items = {}
      for _, x in ipairs(split(a, ";")) do table.insert(items, (num_text(x))) end
      return list_text(items), s:sub(p)
    end
  elseif cmd == "qtylist" or cmd == "SIlist" then
    a, p = arg(s, p); b, p = arg(s, p)
    if a and b then
      local items = {}
      for _, x in ipairs(split(a, ";")) do table.insert(items, qty_text(x, b)) end
      return list_text(items), s:sub(p)
    end
  elseif cmd == "numproduct" or cmd == "qtyproduct" then
    a, p = arg(s, p)
    if cmd == "qtyproduct" then b, p = arg(s, p) end
    if a and (b or cmd == "numproduct") then
      local items = {}
      for _, x in ipairs(split(a, "x")) do
        table.insert(items, b and qty_text(x, b) or (num_text(x)))
      end
      return table.concat(items, NBSP .. "×" .. NBSP), s:sub(p)
    end
  elseif cmd == "ce" or cmd == "pu" then
    a, p = arg(s, p)
    if a then return chem_text(a), s:sub(p) end
  end
  if SIUNITX[cmd] then
    -- příkaz, který převádět umíme, selhal jen kvůli chybnému zápisu
    local list = NO_CONVERTER[cmd] and unconverted or malformed
    if not list:includes("\\" .. cmd) then list:insert("\\" .. cmd) end
  end
  return nil
end

local function RawInline(el)
  if is_latex or (el.format ~= "tex" and el.format ~= "latex") then return nil end
  local out, rest = convert_raw(el.text)
  if out then
    if rest and rest:match("%S") then return { pandoc.Str(out), pandoc.RawInline(el.format, rest) } end
    return pandoc.Str(out)
  end
  note_swallowed(el.text)
end

-- \ce{…} na samostatném řádku je pro pandoc blok
local function RawBlock(el)
  if is_latex or (el.format ~= "tex" and el.format ~= "latex") then return nil end
  local inl, rest = pandoc.Inlines({}), el.text
  while rest and rest:match("%S") do
    local out
    out, rest = convert_raw(rest)
    if not out then
      note_swallowed(el.text)
      return nil
    end
    if #inl > 0 then inl:insert(pandoc.Space()) end
    inl:insert(pandoc.Str(out))
  end
  if #inl > 0 then return pandoc.Para(inl) end
end

CONVERT.RawInline, CONVERT.RawBlock = RawInline, RawBlock

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64(data)
  return ((data:gsub(".", function(x)
    local r, byte = "", x:byte()
    for i = 8, 1, -1 do r = r .. (byte % 2 ^ i - byte % 2 ^ (i - 1) > 0 and "1" or "0") end
    return r
  end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
    if #x < 6 then return "" end
    local c = 0
    for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
    return B64:sub(c + 1, c + 1)
  end) .. ({ "", "==", "=" })[#data % 3 + 1])
end

---------------------------------------------------------------------------
-- celý dokument: přílohy v rukopisu, souhrnná varování
---------------------------------------------------------------------------
-- Prochází bloky i obyčejné Divy (ne uzly Quarta: callouty, plovoucí prostředí).
-- Od první kapitoly .appendix jsou všechny další číslované kapitoly přílohami,
-- stejně jako po \appendix v PDF; nečíslované písmeno nespotřebují.
local function walk_appendices(blocks, st)
  local out = pandoc.Blocks({})
  for _, b in ipairs(blocks) do
    if b.t == "Header" and b.level == 1 then
      if b.classes:includes("appendix") and not st.on then
        st.on = true
        if is_latex then out:insert(pandoc.RawBlock("latex", "\\appendix")) end
      end
      if is_html and b.classes:includes("appendix") then
        -- web by kapitoly .appendix přesunul na konec stránky; ostatní přílohy
        -- by zůstaly na místě a pořadí příloh by se rozházelo
        b.classes = b.classes:filter(function(c) return c ~= "appendix" end)
      end
      if st.on and not is_latex and not b.classes:includes("unnumbered") and not b.classes:includes("-") then
        -- stejná značka, jakou kniha označuje soubory v appendices:, takže Quarto
        -- přílohy čísluje písmeny (Příloha A — …) i v odkazech
        st.n = st.n + 1
        out:insert(pandoc.RawBlock("html", "<!-- quarto-file-metadata: "
          .. base64('{"bookItemType":"appendix","bookItemNumber":' .. st.n .. '}') .. " -->"))
      end
    elseif b.t == "Div" and not b.attributes.__quarto_custom then
      b.content = walk_appendices(b.content, st)
    elseif b.t == "RawBlock" and b.format:match("^la?tex$") and b.text:match("\\appendix%f[^%a]") then
      st.on = true -- \appendix zapsaný ručně
    end
    out:insert(b)
  end
  return out
end

local function Pandoc(doc)
  -- kniha vkládá \appendix i značky sama (appendices: v _quarto.yml)
  local st = { on = false, n = 0 }
  if not IS_BOOK then doc.blocks = walk_appendices(doc.blocks, st) end
  if not is_latex and (st.n > 0 or (BOOK_APX and not is_html)) and EN and APPENDIX_TITLE == "Příloha" then
    warn("appendices are labelled \"Příloha A\" in HTML/EPUB/Word; for an English thesis add "
      .. "crossref: appendix-title: \"Appendix\" to _quarto.yml (see en/_quarto.yml).")
  end
  if not is_latex then
    if #unknown_units > 0 then
      warn(T("neznámé jednotky siunitx pro HTML/EPUB/Word: " .. table.concat(unknown_units, ", ")
        .. " (vypíšou se jménem příkazu).",
        "unknown siunitx units for HTML/EPUB/Word: " .. table.concat(unknown_units, ", ")
        .. " (printed as the command name)."))
    end
    if #unknown_chem > 0 then
      warn(T("v \\ce šablona pro HTML/EPUB/Word nezná " .. table.concat(unknown_chem, ", ")
        .. " (vypíšou se jako text).",
        "in \\ce the template does not know " .. table.concat(unknown_chem, ", ")
        .. " for HTML/EPUB/Word (printed as text)."))
    end
    for _, snip in ipairs(swallowed) do
      warn(T("chybný zápis „" .. snip .. "…“ (chybí argument nebo závorka?): na webu, v EPUB "
        .. "a ve Wordu zmizí i text za ním až do konce odstavce nebo dokumentu. Opravte zápis.",
        "malformed \"" .. snip .. "…\" (missing argument or brace?): in HTML, EPUB and Word the text "
        .. "after it disappears up to the end of the paragraph or document. Please fix it."))
    end
    local bad = pandoc.List()
    for _, c in ipairs(malformed) do
      local covered = false
      for _, snip in ipairs(swallowed) do
        if snip:find(c, 1, true) == 1 then covered = true end
      end
      if not covered then bad:insert(c) end
    end
    if #bad > 0 then
      warn(T("zápis " .. table.concat(bad, ", ") .. " se pro HTML/EPUB/Word nepodařilo převést "
        .. "(chybí argument nebo závorka?); v těchto výstupech chybí.",
        table.concat(bad, ", ") .. " could not be converted for HTML/EPUB/Word "
        .. "(missing argument or brace?); it is missing from these outputs."))
    end
    if #unconverted > 0 then
      warn(T("příkazy " .. table.concat(unconverted, ", ")
        .. " šablona do HTML/EPUB/Wordu nepřevádí, v těchto výstupech chybí.",
        "the template does not convert " .. table.concat(unconverted, ", ")
        .. " to HTML/EPUB/Word; they are missing from these outputs."))
    end
  end
  return doc
end

return {
  { Meta = detect_lang },
  -- shora dolů: odstavec s lang převede svůj obsah sám (slova „až/to“ v jeho jazyce)
  { traverse = "topdown", RawInline = RawInline, RawBlock = RawBlock, Div = lang_attr, Span = lang_attr },
  { Meta = prepare },
  { Pandoc = Pandoc },
}
