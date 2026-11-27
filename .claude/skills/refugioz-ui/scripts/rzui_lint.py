#!/usr/bin/env python3
"""Lint de UI do Refugio Z: confere se arquivos Lua de interface seguem o padrao do kit RZ_UIKit.

Uso:
  python rzui_lint.py                         # varre Contents/mods/*/ (exceto RZ_UIKit e mods de terceiros)
  python rzui_lint.py Contents/mods/RankingZ  # um mod (ou arquivo) especifico
  python rzui_lint.py --kit                   # varre o proprio RZ_UIKit (regras que se aplicam ao kit)
  python rzui_lint.py --strict                # avisos tambem derrubam o codigo de saida

Regras (E = erro, W = aviso):
  E001  substituicao de arquivo vanilla (media/lua/client/ISUI/IS*.lua com nome do vanilla): use wrap
  E002  CRLF em arquivo Lua (o repo usa `* -text`; servidor Linux exige LF)
  E004  BOM UTF-8 no inicio do arquivo Lua
  E003  require com caminho que nao existe no disco com a mesma caixa (case-sensitive no Linux)
  E005  funcao que o Kahlua do jogo NAO tem (next(), utf8.*, goto): da "tried to call nil" so no jogo
        (os testes offline rodam em Lua padrao e nao pegam)
  W010  cor literal {r=..,g=..,b=..} fora dos tokens (use RZUI.T.color)
  W011  fonte fora de T.font: UIFont.* literal em arquivo de UI (use RZUI.T.font)
  W012  vermelho de marca como PREENCHIMENTO (drawRect/fill com accent) em area grande
  W013  ISScrollingListBox (use RZUI.List para listas grandes)
  W015  texto literal em drawText/title (use getText) em arquivo de UI
  W016  mod de UI sem `require=RZ_UIKit` no mod.info (ainda depende de NeatUI?)
  W017  altura de fonte fixa: getFontHeight com numero ou FONT_HGT_* sem getTextManager

Saida: arquivo:linha: CODIGO mensagem. Codigo de saida 1 se houver erro (ou aviso com --strict).
Nao e um parser de Lua: sao heuristicas por linha. Falso positivo? Ajuste a regra aqui, nao o codigo.
"""
import argparse
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[4]
MODS = REPO / "Contents" / "mods"
SKIP_MODS = {"ColdArmsOfChina - TAC", "RZ_UIKit"}          # terceiro / o proprio kit

VANILLA_UI_NAMES = {
    "ISInventoryPage", "ISInventoryPane", "ISCollapsableWindow", "ISPanel", "ISButton",
    "ISUIElement", "ISToolTipInv", "ISToolTip", "ISContextMenu", "ISChat", "ISCharacterScreen",
    "ISCharacterInfoWindow", "ISHealthPanel", "ISVehicleMechanics", "ISHotbar", "ISEquippedItem",
    "ISModalDialog", "ISTextBox", "ISScrollingListBox", "ISPostDeathUI", "ISMoodlesPanel",
}
UI_FILE_HINT = re.compile(r"(ISPanel|ISCollapsableWindow|ISUIElement|ISButton|RZUI|derive\()")

RE_COLOR_LITERAL = re.compile(r"\br\s*=\s*[0-9.]+\s*,\s*g\s*=\s*[0-9.]+\s*,\s*b\s*=\s*[0-9.]+")
RE_UIFONT = re.compile(r"\bUIFont\.(Small|Medium|Large|Title|NewSmall|Cred1|Cred2|Handwritten|Code|Massive|MainMenu1|MainMenu2|Intro|Dialogue|Debug\w*)\b")
RE_REQUIRE = re.compile(r"""^\s*require\s*\(?\s*["']([^"']+)["']""")
RE_DRAWTEXT_LITERAL = re.compile(r"""draw(?:Text|TextCentre|TextRight)\s*\(\s*["'][^"']{3,}["']""")
RE_TITLE_LITERAL = re.compile(r"""\.title\s*=\s*["'][^"']{3,}["']""")
RE_RED_FILL = re.compile(r"""(drawRect|Draw\.fill)\s*\([^)]*["']accent(Hot)?["']""")
RE_FONT_FIXED = re.compile(r"""getFontHeight\s*\(\s*[0-9]""")
RE_NO_KAHLUA = re.compile(r"""(?<![\w.:])(next\s*\(|utf8\.|goto\s+\w)""")


def lua_files(root: pathlib.Path):
    if root.is_file():
        yield root
        return
    for p in root.rglob("*.lua"):
        yield p


def is_client_ui(path: pathlib.Path, text: str) -> bool:
    parts = {x.lower() for x in path.parts}
    return "client" in parts and bool(UI_FILE_HINT.search(text))


def lint_file(path: pathlib.Path, kit_mode: bool):
    findings = []
    raw = path.read_bytes()
    text = raw.decode("utf-8", errors="replace")
    rel = path.relative_to(REPO) if REPO in path.parents else path

    def add(line, code, msg):
        findings.append((str(rel).replace("\\", "/"), line, code, msg))

    if b"\r\n" in raw:
        add(1, "E002", "fim de linha CRLF; use LF")
    if raw.startswith(b"\xef\xbb\xbf"):
        add(1, "E004", "BOM UTF-8 no inicio do arquivo; remova (o PowerShell 5.1 Set-Content -Encoding utf8 adiciona BOM)")

    lowered = [x.lower() for x in path.parts]
    if "isui" in lowered and path.stem in VANILLA_UI_NAMES:
        add(1, "E001", f"{path.name} substitui arquivo vanilla; use wrap do metodo original (ver skin-recipes)")

    lines = text.splitlines()
    for i, line in enumerate(lines, 1):
        m = RE_REQUIRE.match(line)
        if m:
            req = m.group(1)
            if req.startswith(("RZUI/", "ISUI/", "XpSystem/", "Vehicles/", "defines")):
                pass
            # confere caixa apenas para caminhos do proprio mod (media/lua/{client,shared,server}/...)
            for base in path.parents:
                if base.name in ("client", "shared", "server") and base.parent.name == "lua":
                    cand = base / (req + ".lua")
                    if not cand.exists():
                        sib = list((base / pathlib.Path(req).parent).glob("*.lua")) if (base / pathlib.Path(req).parent).exists() else []
                        wrong_case = [s for s in sib if s.stem.lower() == pathlib.Path(req).name.lower()]
                        if wrong_case:
                            add(i, "E003", f"require \"{req}\" difere em maiusculas/minusculas de {wrong_case[0].name}")
                    break

    for i, line in enumerate(lines, 1):
        code = re.sub(r"--.*$", "", line)
        code = re.sub(r"(\"[^\"]*\"|'[^']*')", '""', code)          # ignora texto entre aspas
        if RE_NO_KAHLUA.search(code) and "rzui-lint: ok" not in line:
            add(i, "E005", "funcao ausente no Kahlua do jogo (next/utf8/goto): erro so aparece no jogo; use flag/contador")

    if not is_client_ui(path, text) and not kit_mode:
        return findings

    stripped = [re.sub(r"--.*$", "", l) for l in lines]
    for i, line in enumerate(stripped, 1):
        if "rzui-lint: ok" in lines[i - 1]:      # supressao explicita na propria linha
            continue
        if (RE_COLOR_LITERAL.search(line) and "T.color" not in line and "Tokens" not in path.name
                and not re.search(r"\ba\s*=\s*0\s*[,}]", line)):     # {r=0,g=0,b=0,a=0} = transparente
            add(i, "W010", "cor literal; use RZUI.T.color / nome de token")
        if RE_UIFONT.search(line) and "Tokens" not in path.name:
            add(i, "W011", "UIFont literal; use RZUI.T.font")
        if RE_RED_FILL.search(line):
            add(i, "W012", "vermelho de marca em preenchimento; so detalhes de 2-3 px sao permitidos (confira)")
        if "ISScrollingListBox" in line and "require" not in line:
            add(i, "W013", "ISScrollingListBox; para lista grande use RZUI.List")
        if (RE_DRAWTEXT_LITERAL.search(line) or RE_TITLE_LITERAL.search(line)) and path.name != "Demo.lua":
            add(i, "W015", "texto literal em UI; use getText(\"...\")")
        if RE_FONT_FIXED.search(line):
            add(i, "W017", "altura de fonte fixa; use getTextManager():getFontHeight(...)")
    return findings


def lint_mod_info(mod: pathlib.Path):
    findings = []
    info = None
    for cand in (mod / "42" / "mod.info", mod / "mod.info"):
        if cand.exists():
            info = cand
            break
    if not info:
        return findings
    text = info.read_text(encoding="utf-8", errors="replace")
    sources = [(p, p.read_text(encoding="utf-8", errors="replace")) for p in lua_files(mod)]
    uses_ui = any(is_client_ui(p, t) for p, t in sources)
    # dependencia SOFT (isModActive("RZ_UIKit") + pcall(require, "RZUI/...")) tambem vale: ver README do RankingZ
    soft = any("RZ_UIKit" in t and "RZUI/" in t for p, t in sources if "client" in {x.lower() for x in p.parts})
    if uses_ui and "RZ_UIKit" not in text and not soft:
        findings.append((str(info.relative_to(REPO)).replace("\\", "/"), 1, "W016",
                         "mod com UI sem require=RZ_UIKit" + (" (ainda cita NeatUI)" if "NeatUI" in text else "")))
    return findings


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", nargs="*", type=pathlib.Path)
    ap.add_argument("--kit", action="store_true", help="varre o RZ_UIKit")
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()

    targets = []
    if args.kit:
        targets.append(MODS / "RZ_UIKit")
    if args.paths:
        targets += [p if p.is_absolute() else (pathlib.Path.cwd() / p) for p in args.paths]
    if not targets:
        targets = [m for m in sorted(MODS.iterdir()) if m.is_dir() and m.name not in SKIP_MODS]

    all_f = []
    for t in targets:
        t = t.resolve()
        for f in lua_files(t):
            all_f += lint_file(f, kit_mode=args.kit)
        if t.is_dir() and not args.kit:
            all_f += lint_mod_info(t)

    for rel, line, code, msg in sorted(all_f):
        print(f"{rel}:{line}: {code} {msg}")
    errs = sum(1 for f in all_f if f[2].startswith("E"))
    warns = len(all_f) - errs
    print(f"\n{errs} erro(s), {warns} aviso(s)")
    sys.exit(1 if errs or (args.strict and warns) else 0)


if __name__ == "__main__":
    main()
