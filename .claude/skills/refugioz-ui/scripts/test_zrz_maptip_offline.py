#!/usr/bin/env python3
"""Teste offline do tooltip de zonas no mapa (ZonesRefugioZ / ZRZ_MapTooltip.lua).

Carrega o ZRZ_Shared.lua e o ZRZ_MapTooltip.lua REAIS sobre o motor de UI simulado do kit e confere:
  1. carrega sem erro;
  2. describe(): refugio, zona de perigo, ponto sem zona, sobreposicao (cada grupo de regra vem
     da zona que vence ali), grupo "inherit" cai para a zona de baixo;
  3. render(): atraso do hover, some ao arrastar / sobre filho / fora do mapa, cartao sempre
     dentro do mapa (cantos), 3 erros seguidos desligam;
  4. sem o kit: mesmo cartao com retangulos, sem textura e sem erro;
  6. postos: icone em camadas por tipo x estado, selos, cartao por estado, icone ganha da zona,
     cartao por cima dos icones, arte ausente sem erro;
  5. traducoes: JSON valido e todas as chaves UI_ZRZ_MapTip_* nos 3 idiomas;
  6. previas PNG (PT-BR).

Requisitos: pip install lupa pillow. Uso: python test_zrz_maptip_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import re
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador
from PIL import Image  # noqa: E402

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
ZRZ = K.REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42" / "media" / "lua"
TRANSLATE = ZRZ / "shared" / "Translate"

texts = json.loads((TRANSLATE / "PTBR" / "UI.json").read_text(encoding="utf-8"))
# o jogo devolve o modelo com %1 ja reescrito para a forma Java %1$s (visto no jogo em 2026-11-17)
lua.globals().__zrz_text = lambda key: re.sub(r"%(\d)", r"%\g<1>$s", texts.get(key, key))

ZRZ_MOD = K.REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42"
lua.globals().__tex_exists = lambda path: (K.MOD / path).exists() or (ZRZ_MOD / path).exists()


def _tex_img(path):
    if path not in K.tex_cache:
        src = K.MOD / path
        K.tex_cache[path] = Image.open(src if src.exists() else ZRZ_MOD / path).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img

lua.execute(f'''
package.path = "{(ZRZ / "shared").as_posix()}/?.lua;{(ZRZ / "client").as_posix()}/?.lua;" .. package.path
function isServer() return false end
function isClient() return true end
function getText(k) return __zrz_text(k) end
require "ZRZ_Shared"
require "ZRZ_MapTooltip"

-- mapa vanilla minimo + cliente dos postos, para carregar o ZRZ_OutpostMap.lua real
ISWorldMap = ISUIElement:derive("ISWorldMap")
package.loaded["ISUI/Maps/ISWorldMap"] = true
__outposts = {{ mapRevision = 1, enabled = true, definitions = {{}}, outposts = {{}} }}
__faction = "fac_mine"
ZonesRefugioZ.Outposts = ZonesRefugioZ.Outposts or {{}}
ZonesRefugioZ.Outposts.Client = {{
  getMapSnapshot = function() return __outposts end,
  getSnapshot = function() return {{ playerFactionId = __faction }} end,
}}
ZonesRefugioZ.Client = {{ getMapOverlayEntries = function() return __entries end }}
require "ZRZ_OutpostMap"

local function zone(spec)
  local z, err = ZonesRefugioZ.normalizeZone(spec)
  assert(z, err)
  return z
end

local refuge = zone({{ id = "refuge", name = "Refugio Central", preset = "visual_refuge", priority = 10,
  areas = {{ {{ x1 = 100, y1 = 100, x2 = 199, y2 = 199 }} }} }})
refuge.rules.presentation.title = "Refugio Central"
refuge.rules.presentation.subtitle = "Area protegida"
refuge.rules.protection.mode = "override"
refuge.rules.protection.noBuilding = true
refuge.rules.protection.noScrap = true
refuge.rules.protection.noSafehouse = true
refuge.rules.protection.noFireStart = true
refuge.rules.access.policy = "everyone"

local danger = zone({{ id = "danger", name = "Louisville", preset = "visual_danger", priority = 1,
  areas = {{ {{ x1 = 0, y1 = 0, x2 = 599, y2 = 399 }} }} }})
danger.rules.presentation.danger = "extreme"
danger.rules.pvp.state = "active"
danger.rules.zombies.sprinterChance = 25
danger.rules.zombies.injectionMode = "wave"
danger.rules.zombies.injectionAmount = 40
danger.rules.loot.zombieDropsEnabled = true
danger.rules.loot.zombieDrops = {{ {{ itemId = "Base.Money", enabled = true }} }}

local vip = zone({{ id = "vip", name = "Cofre", preset = "neutral", priority = 50,
  areas = {{ {{ x1 = 300, y1 = 300, x2 = 320, y2 = 320, minZ = 1, maxZ = 2 }} }} }})
vip.rules.access.mode = "override"
vip.rules.access.policy = "faction"

local rad = zone({{ id = "rad", name = "Usina", preset = "neutral", priority = 5,
  areas = {{ {{ x1 = 1000, y1 = 1000, x2 = 1099, y2 = 1099 }} }} }})
rad.rules.radiation.mode = "override"
rad.rules.radiation.damagePerMinute = 3

local hunt = zone({{ id = "hunt", name = "Mata", preset = "neutral", priority = 4,
  areas = {{ {{ x1 = 1050, y1 = 1050, x2 = 1199, y2 = 1199 }} }} }})
hunt.rules.hunting.mode = "override"
hunt.rules.hunting.species = {{ "deer", "rabbit" }}
hunt.rules.hunting.bonusPercent = 50

__zones = {{ refuge, danger, vip, rad, hunt }}
__entries = {{}}
for i, z in ipairs(__zones) do __entries[i] = {{ zone = z }} end

__map = ISWorldMap:new(0, 0, 1280, 720)
__map.mapAPI = {{ uiToWorldX = function(self, x, y) return x / 2 end, uiToWorldY = function(self, x, y) return y / 2 end,
                 worldToUIX = function(self, x, y) return x * 2 end, worldToUIY = function(self, x, y) return y * 2 end }}
function __map:isMouseOverChild() return self.__overChild == true end
function __tip() ZonesRefugioZ.MapTooltip.render(__map, __entries) end
''')
print("ZRZ_Shared e ZRZ_MapTooltip carregaram sem erro.")

Tip = lua.eval("ZonesRefugioZ.MapTooltip")


def lines_of(model):
    return [model.lines[i].text for i in range(1, len(model.lines) + 1)]


def tones_of(model):
    return [model.lines[i].tone for i in range(1, len(model.lines) + 1)]


# ---------- 2) modelo puro -------------------------------------------------------------------------
def check_describe():
    zones = lua.eval("__zones")
    check(Tip.describe(zones, 5000, 5000) is None, "ponto sem zona devia devolver nil")

    m = Tip.describe(zones, 150, 150)   # refugio (prioridade 10) sobre a zona de perigo
    txt = lines_of(m)
    check(m.zoneId == "refuge" and m.title == "Refugio Central", "zona vencedora devia ser o refugio")
    check(m.risk == "Risco: Baixo", f"risco do refugio: {m.risk!r}")
    check(txt[0].startswith("PvP desativado") and tones_of(m)[0] == "bad", f"linha de PvP do refugio: {txt[0]!r}")
    check(any("Área limpa" in t for t in txt), "refugio devia dizer area limpa")
    check(not any("Corredores" in t for t in txt), "regra de zumbi da zona de baixo vazou para o refugio")
    check(any(t == "Proibido: construir, desmontar, criar safehouse, atear fogo" for t in txt),
          f"lista de proibidos: {txt}")
    # loot do refugio e "inherit": vale o da zona de perigo que esta embaixo (168 h = 7 dias)
    check(any(t == "Loot reabastece a cada 7 dias de jogo" for t in txt), f"loot herdado: {txt}")
    forbidden = [i for i, t in enumerate(txt) if t.startswith("Proibido")]
    check(forbidden and tones_of(m)[forbidden[0]] == "bad", "linha de proibido devia ser vermelha (bad)")
    check(not any("$" in t for t in txt + [m.risk, m.others]), f"sobrou marcador de formato: {txt}")
    check(not any("soltam itens" in t for t in txt), "area sem zumbis nao devia anunciar drops de zumbi")
    check(m.others == "Também aqui: Zona de Perigo", f"outras zonas: {m.others!r}")
    check(not any(t.startswith("Acesso") for t in txt), "acesso 'todos' nao devia gerar linha")

    m = Tip.describe(zones, 500, 50)    # so a zona de perigo
    txt = lines_of(m)
    check(m.danger == "extreme" and m.risk == "Risco: Extremo", f"risco: {m.risk!r}")
    check(txt[0].startswith("PvP ativo") and tones_of(m)[0] == "good", f"PvP da zona de perigo: {txt[0]!r}")
    check("Corredores: 25% dos zumbis" in txt, f"corredores: {txt}")
    check(any("Reforços" in t for t in txt), "faltou a linha de reforcos")
    check("Zumbis voltam a cada 3 dias de jogo" in txt, f"respawn de zumbis: {txt}")
    check("Zumbis daqui soltam itens especiais" in txt, "faltou a linha de drops")
    check(m.others == "", "zona sozinha nao devia listar outras")
    check(not any("$" in t for t in txt + [m.risk]), f"sobrou marcador de formato: {txt}")

    m = Tip.describe(zones, 310, 310)   # zona com andares 1-2: o mapa e plano, tem de achar
    txt = lines_of(m)
    check(m.zoneId == "vip", "zona em andar alto devia ser achada no mapa plano")
    check("Acesso: Somente faccoes permitidas" in txt, f"acesso por faccao: {txt}")
    check(txt[0].startswith("PvP desativado"), "PvP vem sempre da zona de cima")

    m = Tip.describe(zones, 1010, 1010)  # so a zona radioativa
    txt = lines_of(m)
    rad = [i for i, t in enumerate(txt) if t.startswith("Radiação")]
    check(rad and txt[rad[0]] == "Radiação: perde vida aqui sem máscara com filtro ou traje Hazmat",
          f"linha de radiacao: {txt}")
    check(rad and tones_of(m)[rad[0]] == "bad", "radiacao devia ser vermelha (bad)")
    check(not any("caça" in t for t in txt), "zona radioativa sozinha nao e de caca")

    m = Tip.describe(zones, 1150, 1150)  # so a zona de caca
    txt = lines_of(m)
    check("Zona de caça: Cervo, Coelho" in txt, f"linha de caca: {txt}")
    check("Armadilhas e coleta de animais: +50%" in txt, f"bonus de caca: {txt}")
    check(not any(t.startswith("Radiação") for t in txt), "caca sozinha nao tem radiacao")

    m = Tip.describe(zones, 1075, 1075)  # as duas: cada grupo vem da zona que vence
    txt = lines_of(m)
    check(m.zoneId == "rad", "radioativa (prioridade 5) devia vencer")
    check(any(t.startswith("Radiação") for t in txt) and "Zona de caça: Cervo, Coelho" in txt,
          f"sobreposicao radiacao + caca: {txt}")
    check(not any("$" in t for t in txt), f"sobrou marcador de formato: {txt}")

    check(Tip.describe(zones, 199.9, 199.9).zoneId == "refuge", "borda interna do refugio")
    check(Tip.describe(zones, 200.0, 150).zoneId == "danger", "logo depois da borda ja e a zona de baixo")
    print("2. modelo puro: ok")


# ---------- 3) desenho -----------------------------------------------------------------------------
def frame_at(mx, my, advance=0):
    lua.execute(f"__mouse.x, __mouse.y = {mx}, {my}; __now = __now + {advance}")
    ops.clear()
    lua.execute("__tip()")
    return list(ops)


def card_rect(op_list):
    xs, ys, xe, ye = [], [], [], []
    for o in op_list:
        if o[0] in ("rect", "border"):
            x, y, w, h = o[1:5]
        elif o[0] == "tex":
            x, y, w, h = o[2:6]
        else:
            continue
        xs.append(x); ys.append(y); xe.append(x + w); ye.append(y + h)
    return min(xs), min(ys), max(xe), max(ye)


def check_render(outdir):
    check(frame_at(300, 300) == [], "tooltip nao devia aparecer no primeiro quadro (atraso)")
    check(frame_at(302, 301, 100) == [], "tooltip apareceu antes do atraso")
    shown = frame_at(304, 302, 150)
    check(len(shown) > 0, "tooltip devia aparecer depois do atraso")
    check(any(o[0] == "tex" for o in shown), "com o kit o cartao devia ter cantos arredondados/icones")
    check(any(o[0] == "text" and o[1] == "Refugio Central" for o in shown), "titulo nao desenhado")

    lua.execute("__map.dragging = true")
    check(frame_at(304, 302, 500) == [], "tooltip devia sumir ao arrastar o mapa")
    lua.execute("__map.dragging = false; __map.__overChild = true")
    frame_at(304, 302, 500)
    check(frame_at(304, 302, 500) == [], "tooltip devia sumir sobre um painel filho do mapa")
    lua.execute("__map.__overChild = false; __map.symbolsUI = { currentTool = {} }")
    frame_at(304, 302, 500)
    check(frame_at(304, 302, 500) == [], "tooltip devia sumir com ferramenta de simbolo ativa")
    lua.execute("__map.symbolsUI = nil")
    frame_at(-50, -50, 500)
    check(frame_at(-50, -50, 500) == [], "tooltip devia sumir com o mouse fora do mapa")

    for mx, my in ((1, 1), (1195, 5), (5, 715), (1195, 715), (1100, 300)):
        frame_at(mx, my, 0)
        o = frame_at(mx, my, 500)
        check(len(o) > 0, f"sem tooltip em {mx},{my}")
        if o:
            x1, y1, x2, y2 = card_rect(o)
            check(x1 >= 0 and y1 >= 0 and x2 <= 1280 and y2 <= 720,
                  f"cartao fora do mapa em {mx},{my}: {x1},{y1},{x2},{y2}")
            for t in (t for t in o if t[0] == "text"):
                check(x1 <= t[2] and t[3] >= y1 and t[3] <= y2, f"texto fora do cartao: {t[1]!r}")

    # previas: refugio (sobreposto) e zona de perigo
    frame_at(300, 300, 0)
    K.rasterize(frame_at(300, 300, 500), "zrz_maptip_refugio.png", outdir, crop=(290, 290, 700, 560))
    frame_at(1000, 100, 0)
    K.rasterize(frame_at(1000, 100, 500), "zrz_maptip_perigo.png", outdir, crop=(640, 90, 1050, 360))
    print("3. desenho: ok")


# ---------- 6) postos no mapa ----------------------------------------------------------------------
TYPES = ["fuel", "food", "medical", "ammo", "workshop", "agriculture", "materials", "tools", "fishing"]
STATES = {   # nome -> runtime publicado pelo servidor
    "free": {},
    "owned": {"status": "owned", "ownerFactionId": "fac_other", "ownerFactionName": "Os Corvos"},
    "mine": {"status": "owned", "ownerFactionId": "fac_mine", "ownerFactionName": "Refugiados"},
    "contest": {"status": "owned", "ownerFactionId": "fac_other", "ownerFactionName": "Os Corvos", "contestOpen": True},
    "mine_contest_danger": {"status": "owned", "ownerFactionId": "fac_mine", "contestOpen": True,
                            "hasZombiesNearby": True},
    "free_danger": {"hasZombiesNearby": True},
}
GRID_API = """__map.mapAPI = {
  uiToWorldX = function(self, x, y) return 990 + x / 2 end, uiToWorldY = function(self, x, y) return 990 + y / 2 end,
  worldToUIX = function(self, x, y) return (x - 990) * 2 end, worldToUIY = function(self, x, y) return (y - 990) * 2 end }"""


def map_frame(mx, my, advance=0):
    lua.execute(f"__mouse.x, __mouse.y = {mx}, {my}; __now = __now + {advance}")
    ops.clear()
    lua.execute("ISWorldMap.render(__map)")
    return list(ops)


def texs(op_list):
    return [o[1].split("/")[-1] for o in op_list if o[0] == "tex" and "/Outposts/" in o[1]]


def check_outposts(outdir):
    check(lua.eval("ZonesRefugioZ.Outposts.Map.describe ~= nil"), "ZRZ_OutpostMap nao expos Map.describe")
    for t in TYPES:
        check((ZRZ_MOD / f"media/ui/ZonesRefugioZ/Outposts/glyph_{t}.png").exists(), f"falta glyph_{t}.png")
        for st in ("free", "active", "danger"):
            check((ZRZ_MOD / f"media/ui/ZonesRefugioZ/Manager/{t}_{st}.png").exists(), f"falta Manager/{t}_{st}.png")
    lua_types = list(lua.eval("ZonesRefugioZ.OUTPOST_TYPES").values())
    check(sorted(lua_types) == sorted(TYPES), f"tipos do mod mudaram: {lua_types}")

    # grade: uma linha por estado, uma coluna por tipo (mundo x2 = tela)
    lua.execute("__outposts.definitions = {}; __outposts.outposts = {}")
    for row, (state, runtime) in enumerate(STATES.items()):
        for col, t in enumerate(TYPES):
            oid = f"{t}_{state}"
            lua.execute(f'__outposts.definitions["{oid}"] = {{ id = "{oid}", revision = 1, name = "Posto {t}", '
                        f'enabled = true, type = "{t}", center = {{ x = {1000 + col * 30}, y = {1000 + row * 30}, z = 0 }} }}')
            rt = lua.eval("{}")
            for k, v in runtime.items():
                rt[k] = v
            lua.globals().__outposts.outposts[oid] = rt
    lua.execute("__outposts.mapRevision = __outposts.mapRevision + 1")
    lua.execute(GRID_API)

    o = map_frame(-50, -50)
    names = texs(o)
    for st in ("free", "owned", "mine", "contest"):
        check(f"plate_{st}.png" in names, f"moldura plate_{st} nao desenhada")
    for t in TYPES:
        n = names.count(f"glyph_{t}.png")
        check(n == len(STATES), f"simbolo {t}: {n} de {len(STATES)}")
    check(names.count("badge_danger.png") == 2 * len(TYPES), "selo de zumbis em quantidade errada")
    check(names.count("badge_contest.png") == 2 * len(TYPES), "selo de disputa em quantidade errada")
    check(names.count("badge_mine.png") == 2 * len(TYPES), "selo de bandeira em quantidade errada")
    K.rasterize(o, "zrz_postos_mapa.png", outdir, crop=(0, 0, 560, 360))

    def card(oid):
        d = lua.eval(f'ZonesRefugioZ.Outposts.Map.describe("{oid}", __outposts.definitions["{oid}"], '
                     f'__outposts.outposts["{oid}"], __faction)')
        return d, lines_of(d), tones_of(d)

    d, txt, tone = card("fuel_free")
    check(d.title == "Posto fuel" and d.subtitle == "Posto de combustível", f"cabecalho: {d.title!r} / {d.subtitle!r}")
    check(txt[0] == "Livre: pode ser reivindicado" and tone[0] == "good", f"posto livre: {txt}")
    check(txt[-1] == "Produz: combustível", f"linha do tipo: {txt}")
    d, txt, tone = card("ammo_owned")
    check(txt[0] == "Ocupado por Os Corvos" and tone[0] == "bad", f"posto de outra faccao: {txt}")
    d, txt, tone = card("food_mine")
    check(txt[0] == "Posto da sua facção" and tone[0] == "good", f"posto proprio: {txt}")
    d, txt, tone = card("tools_contest")
    check(any(t.startswith("Em disputa") and "lances" in t for t in txt), f"disputa: {txt}")
    d, txt, tone = card("fishing_mine_contest_danger")
    check(d.state == "contest" and txt[0] == "Posto da sua facção", f"proprio em disputa: {d.state} {txt}")
    check(any("manutenção" in t for t in txt) and "Zumbis por perto" in txt, f"proprio em disputa: {txt}")
    check(not any("$" in t for t in txt), f"sobrou marcador de formato: {txt}")
    lua.execute("__saved = __faction; __faction = nil")
    d, txt, tone = card("food_mine")
    check(txt[0].startswith("Ocupado por"), "sem faccao o posto nao pode aparecer como seu")
    lua.execute("__faction = __saved")

    # hover: o icone ganha da zona; fora do icone o cartao do posto some
    ix, iy = (1000 + 4 * 30 - 990) * 2, (1000 + 3 * 30 - 990) * 2      # workshop_contest
    map_frame(ix + 3, iy - 4)
    o = map_frame(ix + 3, iy - 4, 500)
    check(any(x[0] == "text" and x[1] == "Oficina mecânica" for x in o), "tooltip do posto nao apareceu sobre o icone")
    if any(x[0] == "text" and x[1] == "Oficina mecânica" for x in o):
        last_icon = max(i for i, x in enumerate(o) if x[0] == "tex" and "/Outposts/" in x[1])
        first_card = min(i for i, x in enumerate(o) if x[0] == "text" and x[1] == "Oficina mecânica")
        check(first_card > last_icon, "o cartao tem de ser desenhado depois dos icones")
    K.rasterize(o, "zrz_postos_tooltip.png", outdir, crop=(0, 0, 640, 400))
    map_frame(ix + 30, iy + 30)
    o = map_frame(ix + 30, iy + 30, 500)
    check(not any(x[0] == "text" and x[1] == "Oficina mecânica" for x in o), "tooltip do posto ficou fora do icone")

    # arte ausente: quadrado na cor do estado, sem erro
    lua.globals().__tex_exists = lambda path: False
    lua.execute('package.loaded["ZRZ_OutpostMap"] = nil; ZonesRefugioZ._outpostMapLoaded = nil; '
                'ISWorldMap.render = function() end; require "ZRZ_OutpostMap"')
    o = map_frame(-50, -50)
    check(len([x for x in o if x[0] == "rect"]) >= len(TYPES) * len(STATES), "sem arte devia cair no quadrado colorido")
    check(texs(o) == [], "sem arte nao pode haver textura de posto")
    lua.globals().__tex_exists = lambda path: (K.MOD / path).exists() or (ZRZ_MOD / path).exists()
    print("6. postos no mapa: ok")


def check_no_kit(outdir):
    lua.execute("__kit = RZUI; RZUI = nil")
    frame_at(1000, 100, 0)
    o = frame_at(1000, 100, 500)
    check(len(o) > 0, "sem o kit o tooltip devia continuar aparecendo")
    check(not any(x[0] == "tex" for x in o), "sem o kit nao pode haver textura do kit")
    check(any(x[0] == "border" for x in o), "sem o kit o cartao usa contorno reto")
    K.rasterize(o, "zrz_maptip_sem_kit.png", outdir, crop=(640, 90, 1050, 360))
    lua.execute("RZUI = __kit")
    print("4. sem o kit: ok")


def check_guard():
    lua.execute("__api = __map.mapAPI; __map.mapAPI = { uiToWorldX = function() error('boom') end }")
    for _ in range(3):
        check(frame_at(300, 300, 500) == [], "erro no tooltip nao pode desenhar nem propagar")
    lua.execute("__map.mapAPI = __api")
    frame_at(300, 300, 0)
    check(frame_at(300, 300, 500) == [], "depois de 3 erros o tooltip devia ficar desligado")
    print("3b. protecao contra erro: ok")


# ---------- 5) traducoes ---------------------------------------------------------------------------
def check_translations():
    source = (ZRZ / "client" / "ZRZ_MapTooltip.lua").read_text(encoding="utf-8")
    keys = set(re.findall(r'"(UI_ZRZ_MapTip_[A-Za-z_]+)"', source))
    keys -= {"UI_ZRZ_MapTip_PvP_", "UI_ZRZ_MapTip_No_"}
    keys |= {f"UI_ZRZ_MapTip_PvP_{s}" for s in ("disabled", "optional", "active")}
    keys |= {f"UI_ZRZ_MapTip_No_{k}" for k in re.findall(r'key = "(no[A-Za-z]+)"', source)}
    check(len(keys) >= 20, f"poucas chaves encontradas no Lua: {len(keys)}")
    for lang in ("PTBR", "PT", "EN"):
        data = json.loads((TRANSLATE / lang / "UI.json").read_text(encoding="utf-8"))
        for key in sorted(keys):
            check(key in data, f"{lang}/UI.json sem a chave {key}")
    raw = (ZRZ / "client" / "ZRZ_MapTooltip.lua").read_bytes()
    check(b"\r\n" not in raw, "ZRZ_MapTooltip.lua com CRLF")
    check(not raw.startswith(b"\xef\xbb\xbf"), "ZRZ_MapTooltip.lua com BOM")
    print("5. traducoes e formato do arquivo: ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=None)
    args = ap.parse_args()
    outdir = args.out or pathlib.Path(tempfile.mkdtemp(prefix="zrz_maptip_"))
    outdir.mkdir(parents=True, exist_ok=True)
    check_describe()
    check_render(outdir)
    check_no_kit(outdir)
    check_outposts(outdir)
    check_guard()
    check_translations()
    print("previas em:", outdir)
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTUDO OK")


if __name__ == "__main__":
    main()
