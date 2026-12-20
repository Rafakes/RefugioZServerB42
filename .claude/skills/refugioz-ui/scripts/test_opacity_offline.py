#!/usr/bin/env python3
"""Teste offline da TRANSPARENCIA por regiao (RZUI/Opacity.lua), sobre as replicas do vanilla de
test_skins_offline.py, sem abrir o jogo.

Confere:
  1. aba Mods: secao "Refugio Z - Transparencia" logo apos a do kit, com a descricao e 1 slider por
     regiao (0..MAX, passo STEP, padrao DEFAULT = 5) na ordem de RZUI.Opacity.REGIONS; valor fora da faixa ou
     invalido no ModOptions.ini e limitado / volta ao padrao;
  2. transparencia 0 = exatamente o desenho de multiplicador 1 (nenhuma operacao a mais);
  3. 50% em todas as regioes: SO o alfa muda, e so o das superficies (metade exata); texto, contornos,
     vermelho, linha selecionada / sob o mouse e cor de estado identicos; a coluna dos icones, a faixa
     e os botoes do cabecalho do inventario (preto opaco do vanilla) tambem caem pela metade;
  4. cada regiao so mexe na propria area (inventario, menu, tooltips, pop-up, janelas, paineis);
  5. skins desligadas + MAX% = vanilla identico (a transparencia nao vaza para o desenho vanilla);
  6. botoes do cabecalho: prerender da instancia = vanilla com a skin desligada ou 0%; sem residuo;
     botao que outro mod ja sobrescreveu nao e tocado;
  7. janela do kit (RZUI.Window) segue `opacityRegion` ("kit" por padrao; o painel de equipamento
     usa "inventory");
  8. previas sobre um "mundo" listrado: opacity_00.png, opacity_50.png, opacity_90.png.

Requisitos: pip install lupa pillow. Uso: python test_opacity_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_skins_offline as ST   # replicas do vanilla + skins carregadas (so o setup roda no import)

K = ST.K
lua, ops, check, failures = K.lua, K.ops, K.check, K.failures

REGIONS = [lua.eval(f"RZUI.Opacity.REGIONS[{i}]") for i in range(1, lua.eval("#RZUI.Opacity.REGIONS") + 1)]
MAX, STEP = lua.eval("RZUI.Opacity.MAX"), lua.eval("RZUI.Opacity.STEP")
DEFAULT = lua.eval("RZUI.Opacity.DEFAULT")

# objetos da cena (__objs de test_skins_offline) que cada regiao pinta
REGION_OBJS = {
    "inventory": [1],              # janela (a lista e os botoes do cabecalho sao filhos dela)
    "menu": [3],
    "tooltip": [4, 5],
    "dialogs": [6],
    "windows": [8, 12],            # janela do personagem (+ abas) e janela "Joypad"
    "panels": [13, 14, 15, 16, 17],
}


def set_opacity(region, value):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit_Opacity"):getOption("opacity_{region}").value = {value}')


def set_all(value):
    for r in REGIONS:
        set_opacity(r, value)


def scene(mode="wrapped"):
    return ST.norm(ST.run_scene(mode))


def color(name):
    c = lua.eval(f"RZUI.T.color.{name}")
    return (round(c["r"], 4), round(c["g"], 4), round(c["b"], 4))


def alpha_rgb(o):
    """(a, (r, g, b)) de uma operacao rect/border/tex; None para texto/clip."""
    if o[0] in ("rect", "border"):
        return o[5], (o[6], o[7], o[8])
    if o[0] == "tex":
        return o[6], (o[7], o[8], o[9])
    return None


def same_but_alpha(o0, o1):
    if o0[0] != o1[0] or len(o0) != len(o1):
        return False
    ia = 5 if o0[0] in ("rect", "border") else 6 if o0[0] == "tex" else None
    if ia is None:
        return False
    return all(o0[i] == o1[i] for i in range(len(o0)) if i != ia)


def bbox(idx):
    return tuple(lua.eval(f"__objs[{idx}]:{m}") for m in ("absX()", "absY()")) + \
        (lua.eval(f"__objs[{idx}].width"), lua.eval(f"__objs[{idx}].height"))


def inside(o, boxes):
    x, y = (o[2], o[3]) if o[0] == "tex" else (o[1], o[2])
    return any(bx - 1 <= x <= bx + bw + 1 and by - 1 <= y <= by + bh + 1 for bx, by, bw, bh in boxes)


# 1) aba Mods ----------------------------------------------------------------------------------------

def check_options():
    summary = lua.execute('''
      local out = {}
      local data = PZAPI.ModOptions.Data
      local iKit, iOp
      for i, o in ipairs(data) do
        if o.modOptionsID == "RZ_UIKit" then iKit = i end
        if o.modOptionsID == "RZ_UIKit_Opacity" then iOp = i end
      end
      table.insert(out, tostring(iKit) .. ">" .. tostring(iOp))
      local page = PZAPI.ModOptions:getOptions("RZ_UIKit_Opacity")
      for _, opt in ipairs(page.data) do
        if opt.type == "slider" then
          table.insert(out, opt.id .. ":" .. opt.min .. ":" .. opt.max .. ":" .. opt.step .. ":" .. opt.value .. ":" .. opt.name)
        else
          table.insert(out, opt.type .. ":" .. tostring(opt.text))
        end
      end
      return table.concat(out, "|")
    ''').split("|")
    i_kit, i_op = summary[0].split(">")
    check(i_kit != "nil" and i_op != "nil" and int(i_op) == int(i_kit) + 1,
          f"secao de transparencia deveria vir logo apos a do kit na aba Mods (kit={i_kit}, transparencia={i_op})")
    check(summary[1] == "description:UI_RZUI_Opacity_Desc", f"a secao deveria abrir com a descricao: {summary[1]}")
    sliders = summary[2:]
    check([s.split(":")[0] for s in sliders] == [f"opacity_{r}" for r in REGIONS],
          f"sliders fora da ordem de RZUI.Opacity.REGIONS: {sliders}")
    for s in sliders:
        sid, mn, mx, st, val, name = s.split(":")
        rmax, rdef = lua.eval(f'RZUI.Opacity.limits("{sid[len("opacity_"):]}")')
        check((mn, mx, st, val) == ("0", str(rmax), str(STEP), str(rdef)), f"{sid}: faixa/padrao errados ({mn}..{mx}, passo {st}, padrao {val})")
        check(name == f"UI_RZUI_Opt_{sid}", f"{sid}: chave de traducao errada ({name})")
    # o tickbox do kit continua na secao do kit (nao foi parar na de transparencia)
    check(lua.eval('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_inventory") ~= nil'),
          "skin_inventory deveria continuar na secao do kit")
    check(lua.eval('PZAPI.ModOptions:getOptions("RZ_UIKit_Opacity"):getOption("skin_inventory") == nil'),
          "tickbox caiu na secao de transparencia")

    # valores salvos fora da faixa / invalidos (ModOptions.ini editado a mao)
    cases = [(f"{MAX + 60}", MAX), ("-10", 0), ('"abc"', DEFAULT), ("nil", DEFAULT), ("35", 35)]
    for raw, expect in cases:
        set_opacity("inventory", raw)
        got = lua.eval('RZUI.Opacity.percent("inventory")')
        check(got == expect, f"valor salvo {raw} deveria virar {expect}, virou {got}")
    set_opacity("inventory", 50)
    check(abs(lua.eval('RZUI.Opacity.mul("inventory")') - 0.5) < 1e-9, "50% deveria dar multiplicador 0.5")
    set_opacity("inventory", MAX)
    check(abs(lua.eval('RZUI.Opacity.mul("inventory")') - (1 - MAX / 100)) < 1e-9, "MAX% deveria dar multiplicador 1 - MAX/100")
    check(lua.eval('RZUI.Opacity.mul("regiao_inexistente")') == 1, "regiao desconhecida deveria dar multiplicador 1")
    set_all(0)
    print(f"1) aba Mods: secao de transparencia logo apos a do kit, descricao + {len(sliders)} sliders "
          f"(0..{MAX}, passo {STEP}, padrao {DEFAULT}); valores invalidos limitados")


# 2) 0% = multiplicador 1 ------------------------------------------------------------------------------

def check_zero_is_identity():
    ST.set_skins(True)
    ST.reset_skin_state()
    set_all(0)
    s0 = scene()
    lua.execute("__realMul = RZUI.Opacity.mul; RZUI.Opacity.mul = function() return 1 end")
    try:
        s1 = scene()
    finally:
        lua.execute("RZUI.Opacity.mul = __realMul")
    check(s0 == s1, "transparencia 0 deveria desenhar exatamente como multiplicador 1")
    print(f"2) 0%: {len(s0)} operacoes, identicas ao multiplicador 1")
    return s0


# 3) 50%: so o alfa das superficies ----------------------------------------------------------------------

def check_half(s0):
    set_all(50)
    s5 = scene()
    set_all(0)
    check(len(s5) == len(s0), f"50% mudou a quantidade de operacoes ({len(s0)} -> {len(s5)})")
    if len(s5) != len(s0):
        return
    accent, hover, good, window, title = (color(n) for n in ("accent", "hover", "good", "window", "title"))
    changed, bad = [], []
    for o0, o5 in zip(s0, s5):
        if o0 == o5:
            continue
        if not same_but_alpha(o0, o5):
            bad.append((o0, o5))
            continue
        a0, _ = alpha_rgb(o0)
        a5, _ = alpha_rgb(o5)
        if abs(a5 - a0 * 0.5) > 1e-3:
            bad.append((o0, o5))
            continue
        changed.append((o0, o5))
    check(not bad, f"50% mudou algo alem de cortar o alfa pela metade: {bad[:3]}")
    kinds = {o0[0] for o0, _ in changed}
    check("text" not in kinds and "border" not in kinds, f"texto ou contorno mudou: {kinds}")
    for o0, _ in changed:
        a, rgb = alpha_rgb(o0)
        check(rgb != accent, f"vermelho (detalhe) nao deveria mudar: {o0}")
        check(rgb != good, f"cor de estado (progresso) nao deveria mudar: {o0}")
        check(not (rgb == hover and a in (1.0, 0.5)), f"linha selecionada / sob o mouse nao deveria mudar: {o0}")
    # toda superficie `window` e `title` caiu pela metade
    for name, rgb in (("window", window), ("title", title)):
        surf = [o for o in s0 if alpha_rgb(o) and alpha_rgb(o)[1] == rgb and o[0] != "border"]
        n_changed = sum(1 for o0, _ in changed if alpha_rgb(o0)[1] == rgb)
        check(len(surf) > 10 and n_changed == len(surf), f"superficies `{name}`: {n_changed}/{len(surf)} ficaram transparentes")
    # preto opaco do vanilla no inventario: coluna dos icones (0.6), faixa e botoes do cabecalho (1.0)
    page = bbox(1)
    black = lambda o, a: o[0] == "rect" and o[5:9] == (a, 0.0, 0.0, 0.0) and inside(o, [page])
    check(sum(1 for o in s0 if black(o, 0.6)) == 1 and sum(1 for o in s5 if black(o, 0.3)) == 1,
          "coluna dos icones (0.6 preto) deveria ir a 0.3")
    n_head = sum(1 for o in s0 if black(o, 1.0))
    check(n_head == 4 and sum(1 for o in s5 if black(o, 0.5)) == 4 and sum(1 for o in s5 if black(o, 1.0)) == 0,
          f"faixa + 3 botoes do cabecalho (1.0 preto) deveriam ir a 0.5 (achei {n_head} em 0%)")
    print(f"3) 50% em tudo: {len(changed)} superficies com alfa pela metade; texto, contornos, vermelho, "
          f"selecao e estado intactos; cabecalho e coluna dos icones acompanham")


# 4) cada regiao so mexe na propria area ------------------------------------------------------------------

def check_isolation(s0):
    for region, idxs in REGION_OBJS.items():
        set_all(0)
        set_opacity(region, 50)
        s = scene()
        boxes = [bbox(i) for i in idxs]
        diff = [o5 for o0, o5 in zip(s0, s) if o0 != o5]
        check(len(diff) > 0, f"regiao {region}: 50% nao mudou nada")
        out = [o for o in diff if not inside(o, boxes)]
        check(not out, f"regiao {region} mexeu fora da propria area: {out[:3]}")
    set_all(0)
    print(f"4) isolamento: cada uma das {len(REGION_OBJS)} regioes da cena so muda a propria area")


# 5) skins desligadas: vanilla identico -------------------------------------------------------------------

def check_off_is_vanilla():
    ST.set_skins(False)
    ST.reset_skin_state()
    set_all(MAX)
    v, w = scene("vanilla"), scene("wrapped")
    check(v == w, "skins desligadas + transparencia maxima deveria ser o vanilla identico")
    set_all(0)
    ST.set_skins(True)
    print(f"5) skins desligadas + {MAX}%: {len(v)} operacoes, identicas ao vanilla")


# 6) botoes do cabecalho -----------------------------------------------------------------------------------

def check_header_buttons():
    ST.set_skins(True)
    ST.reset_skin_state()
    lua.execute('''
      __hp = __newPage(0, 0, 400, 300)
      __hpane = __newPane(__hp)
      __custom = function(self) self:drawRect(0, 0, 1, 1, 1, 1, 0, 1) end
      __hpane.typeHeader.prerender = __custom          -- "outro mod" ja sobrescreveu este
      __hpane:renderdetails()
    ''')
    check(lua.eval("rawget(__hpane.nameHeader, 'prerender') ~= nil"), "botao Tipo nao recebeu o prerender da transparencia")
    check(lua.eval("__hpane.typeHeader.prerender == __custom"), "prerender de outro mod no botao Categoria foi trocado")

    def btn_ops(expr):
        ops.clear()
        lua.execute(expr)
        return ST.norm(list(ops))

    vanilla = btn_ops("ISButton.prerender(__hpane.nameHeader)")
    set_opacity("inventory", 0)
    check(btn_ops("__hpane.nameHeader:prerender()") == vanilla, "botao do cabecalho a 0% deveria ser o vanilla")
    ST.set_skins(False)
    set_opacity("inventory", 50)
    check(btn_ops("__hpane.nameHeader:prerender()") == vanilla, "botao do cabecalho com skin desligada deveria ser o vanilla")
    ST.set_skins(True)
    faded = btn_ops("__hpane.nameHeader:prerender()")
    bg = [o for o in faded if o[0] == "rect"]
    check(len(bg) == 1 and bg[0][5:9] == (0.5, 0.0, 0.0, 0.0), f"fundo do botao a 50% deveria ser 0.5 preto: {bg}")
    check([o for o in faded if o[0] == "border"] == [o for o in vanilla if o[0] == "border"], "contorno do botao mudou")
    check(lua.eval("rawget(__hpane.nameHeader, 'drawRect') == nil"), "sobreposicao temporaria ficou no botao")
    set_opacity("inventory", 0)
    print("6) botoes do cabecalho: vanilla a 0% e com a skin desligada, fundo pela metade a 50%, sem residuo; "
          "o de outro mod ficou intacto")


# 7) janela do kit ----------------------------------------------------------------------------------------

def check_kit_window():
    lua.execute('__kw = RZUI.Window:new(10, 10, 300, 200, "Teste")')

    def win_ops():
        ops.clear()
        lua.execute("__kw:prerender()")
        return ST.norm(list(ops))

    set_all(0)
    base = win_ops()
    set_opacity("kit", 50)
    half = win_ops()
    window, title = color("window"), color("title")
    pairs = [(a, b) for a, b in zip(base, half) if alpha_rgb(a) and alpha_rgb(a)[1] in (window, title)]
    check(len(pairs) > 4 and all(abs(alpha_rgb(b)[0] - alpha_rgb(a)[0] * 0.5) < 1e-3 for a, b in pairs),
          "janela do kit a 50% deveria ter corpo e barra de titulo pela metade")
    check(all(a == b for a, b in zip(base, half) if a[0] in ("text", "border") or (alpha_rgb(a) or (0, None))[1] == color("accent")),
          "janela do kit: texto/contorno/vermelho mudaram")
    lua.execute('__kw.opacityRegion = "inventory"')
    check(win_ops() == base, "janela com opacityRegion = inventory nao deveria seguir o slider do kit")
    set_opacity("inventory", 50)
    check(win_ops() == half, "janela com opacityRegion = inventory deveria seguir o slider do inventario")
    set_all(0)
    print("7) janela do kit: segue o slider `kit`; com opacityRegion = inventory segue o do inventario")


# 8) previas ------------------------------------------------------------------------------------------------

def world():
    """Um 'mundo' listrado com objetos coloridos, para ver o que aparece atras das janelas."""
    w = []
    for i, x in enumerate(range(0, K.SCREEN_W, 40)):
        c = (0.30, 0.36, 0.26) if i % 2 == 0 else (0.46, 0.42, 0.32)
        w.append(("rect", x, 0, 40, K.SCREEN_H, 1.0) + c)
    for x, y, c in ((120, 120, (0.85, 0.75, 0.2)), (300, 200, (0.75, 0.2, 0.2)), (560, 120, (0.2, 0.55, 0.85)),
                    (200, 440, (0.85, 0.75, 0.2)), (640, 440, (0.75, 0.2, 0.2)), (900, 600, (0.2, 0.55, 0.85))):
        w.append(("rect", x, y, 60, 60, 1.0) + c)
    return w


def previews(outdir):
    K.tex_img = ST._standin_tex_img
    ST.set_skins(True)
    ST.reset_skin_state()
    for v in (0, 50, MAX):
        set_all(v)
        K.rasterize(world() + ST.run_scene("wrapped"), f"opacity_{v:02d}.png", outdir, crop=(20, 20, 1260, 700), scale=1)
    set_all(0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    check_options()
    s0 = check_zero_is_identity()
    check_half(s0)
    check_isolation(s0)
    check_off_is_vanilla()
    check_header_buttons()
    check_kit_window()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes de transparencia passaram.")


if __name__ == "__main__":
    main()
