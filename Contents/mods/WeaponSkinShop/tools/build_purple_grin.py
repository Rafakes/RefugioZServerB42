"""Build the Purple Grin collection and its hand-positioned M16A2 artwork."""
import argparse
from pathlib import Path
import re

import moderngl
from PIL import Image

from build_blueprint_family import PRIMITIVES
from build_camos import build
from build_legendary import bake as bake_family, blocks, render_icons, write
from build_m4a1_seafoam import MAGAZINE, MAG_TEXTURE, MEDIA, bake, load_meshes, preview

FINISH = 'PurpleGrin'
FINISHES = {FINISH: ('purplegrin', (0.84, 0.33, 1.00), 'Riso Violeta', 'Purple Grin')}
MODEL = 'M16A2'
BOLT = 'M16A2_BOLT'
TEXTURE = 'weapons/firearms/assault_rifles/M16A2'

CLOWN = '''
vec3 clown(vec3 base, vec2 p) {
    vec3 ink = vec3(0.045,0.034,0.076);
    vec3 ivory = vec3(0.99,0.95,0.87);
    vec3 lime = vec3(0.54,0.93,0.19);
    vec3 scarlet = vec3(0.96,0.055,0.24);
    float dome = length((p-vec2(0.0,0.15))*vec2(1.44,1.13))-0.82;
    float jaw = length((p+vec2(0.0,0.35))*vec2(1.83,1.37))-0.66;
    float face = min(dome,jaw);
    base = mix(base,ink,fill(face-0.085));
    base = mix(base,ivory,fill(face));
    vec2 eye = vec2(abs(p.x)-0.25,p.y-0.30);
    eye.y -= eye.x*0.51;
    float makeup = abs(eye.x)*1.20 + abs(eye.y)*0.81 - 0.25;
    base = mix(base,ink,fill(makeup-0.04));
    base = mix(base,lime,fill(makeup));
    float pupil = length((eye+vec2(0.033,0.012))*vec2(1.63,1.18))-0.084;
    base = mix(base,ink,fill(pupil));
    float eyebrow = line(eye,vec2(-0.10,0.10),vec2(0.16,0.28),0.039);
    base = mix(base,ink,eyebrow);
    vec2 smile = vec2(p.x,p.y+0.28-0.73*p.x*p.x);
    float mouth = length(smile*vec2(1.32,2.98))-0.49;
    base = mix(base,ink,fill(mouth-0.093));
    base = mix(base,scarlet,fill(mouth-0.045));
    base = mix(base,ink,fill(mouth+0.060));
    vec2 teeth = vec2(smile.x,smile.y-0.040);
    base = mix(base,ivory,box(teeth,vec2(0.237,0.055),0.04));
    base = mix(base,scarlet,box(smile+vec2(0.0,0.077),vec2(0.126,0.044),0.031));
    float nose = length(p-vec2(0.0,0.006))-0.143;
    base = mix(base,ink,fill(nose-0.038));
    base = mix(base,scarlet,fill(nose));
    base = mix(base,vec3(1.0,0.64,0.68),fill(length(p-vec2(-0.041,0.050))-0.037));
    return base;
}

vec3 purplePaint(vec2 p, vec2 uv) {
    vec3 metal = vec3(0.15,0.14,0.20);
    vec3 violet = vec3(0.40,0.10,0.73);
    vec3 magenta = vec3(0.88,0.17,0.96);
    float spray = sin(p.x*2.7 + cos(p.y*2.1)*0.78) * 0.69 + sin(p.y*4.8-p.x*1.8)*0.31;
    vec3 paint = mix(metal,violet,smoothstep(0.15,0.61,spray));
    paint = mix(paint,magenta,smoothstep(0.52,0.91,spray));
    vec2 cell = floor(p*2.60);
    vec2 jitter = (vec2(hash(cell+0.19),hash(cell+3.41))-0.5)*0.46;
    vec2 fleck = fract(p*2.60)-0.5-jitter;
    float radius = 0.10 + 0.24*hash(cell);
    float drops = fill(length(fleck*vec2(0.78,1.36))-radius);
    float worn = hash(floor(uv*720.0));
    return mix(paint,magenta,drops*(0.38+worn*0.45)*step(0.27,hash(cell+2.1)));
}
'''


def family_shader(_):
    return PRIMITIVES + CLOWN + '''
vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base,vec3(0.299,0.587,0.114));
    vec3 paint = purplePaint(uv*19.0,uv);
    vec2 center = floor(uv*6.0);
    vec2 p = fract(uv*6.0)-0.5;
    float angle = (hash(center)-0.5)*0.54;
    p = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
    paint = clown(paint,p*vec2(2.75,2.2));
    float wear = smoothstep(0.49,0.95,luma);
    return mix(base,paint*(0.72+luma*0.65),smoothstep(0.015,0.113,luma)*(0.96-wear*0.29));
}
'''


M16_PAINT = '''#version 330
uniform sampler2D original;
uniform int part;
in vec2 uv;
in vec3 point;
out vec4 color;
''' + PRIMITIVES + CLOWN + '''
void main() {
    vec4 base = texture(original,uv);
    float luma = dot(base.rgb,vec3(0.299,0.587,0.114));
    vec2 p = vec2(point.y,-point.z);
    vec3 paint = purplePaint(p*51.0,uv);
    float wear = smoothstep(0.50,0.90,luma);
    float coat = (0.68+smoothstep(0.035,0.22,luma)*0.29)*(1.0-wear*0.24);
    if (part == 0) {
        float streak = sin(p.x*66.0+sin(p.y*94.0)*1.89);
        vec3 violet = mix(vec3(0.38,0.06,0.74),vec3(0.91,0.19,0.98),smoothstep(-0.16,0.72,streak));
        float guard = smoothstep(0.14,0.17,p.x)*(1.0-smoothstep(0.345,0.351,p.x));
        float top = smoothstep(0.036,0.054,p.y);
        float lower = 1.0-smoothstep(0.009,0.015,p.y);
        paint = mix(paint,violet,guard*clamp(top+lower,0.0,1.0));
        float stock = 1.0-smoothstep(-0.044,-0.029,p.x);
        float stockFade = smoothstep(-0.018,0.026,p.y+sin(p.x*144.0)*0.009);
        paint = mix(paint,mix(violet,vec3(0.17,0.16,0.23),stockFade*0.82),stock*0.76);
        vec2 badge = (p-vec2(0.084,0.016))/vec2(0.046,0.029);
        badge.x *= point.x < 0.0 ? -1.0 : 1.0;
        float side = smoothstep(0.005,0.012,abs(point.x));
        paint = mix(paint,clown(paint,badge),side);
        if (p.x > 0.374) coat *= 0.42;
    } else if (part == 1) {
        coat *= 0.47;
    } else {
        float lower = 1.0-smoothstep(-0.084,-0.036,p.y);
        paint = mix(paint,vec3(0.62,0.12,0.91),lower*0.65);
    }
    paint *= 0.79 + luma*0.57;
    color = vec4(mix(base.rgb,paint,coat),1.0);
}
'''


def write_m16_scripts(source):
    marz = source/'scripts/MarzWeapons'
    model_file = marz/'models/weapons/assault_rifles.txt'
    weapon_file = marz/'items/weapons/assault_rifles.txt'
    magazine_file = marz/'models/ammunition/assault_rifles_magazines.txt'
    models = dict(blocks(model_file.read_text(encoding='utf-8')))
    magazines = dict(blocks(magazine_file.read_text(encoding='utf-8')))
    weapon = dict(blocks(weapon_file.read_text(encoding='utf-8')))[MODEL]
    definitions = []
    for name, block, texture, target in (
        (MODEL, models[MODEL], TEXTURE, MODEL),
        (BOLT, models[BOLT], TEXTURE, MODEL),
        (MAGAZINE, magazines[MAGAZINE], MAG_TEXTURE.removesuffix('.png'), MAGAZINE),
    ):
        definition = re.sub(r'\bmodel\s+' + name + r'\b', f'model {name}_{FINISH}', block, count=1)
        definitions.append(definition.replace(texture, f'WSS/{FINISH}/{target}'))
    parts = []
    for line in weapon.splitlines():
        if not line.lstrip().startswith('ModelWeaponPart'): continue
        part = line.split('=', 1)[1].strip()
        for name in (BOLT, MAGAZINE):
            part = part.replace(f' MarzGuns.{name} ', f' WeaponSkinShop.{name}_{FINISH} ')
        parts.append(f'        ModelWeaponPart = {part}')
    definitions.append('\n'.join([
        f'    item PunkParts_{MODEL}_{FINISH} {{', '        ItemType = base:weapon,',
        '        DisplayCategory = WSS_RenderTemplate,', '        Weight = 0.0,', *parts, '    }',
    ]))
    write(MEDIA/'scripts'/f'WSS_{FINISH}_{MODEL}.txt', 'module WeaponSkinShop {\n'+'\n'.join(definitions)+'\n}\n')


def create(source):
    exclude = (f'{MODEL}_DeadStatic', f'PunkParts_{MODEL}_DeadStatic')
    build(finishes=FINISHES, paint=family_shader, prefix='purple_grin', exclude=exclude)
    bake_family(source, finishes=FINISHES, shader_source=family_shader, script_pattern='WSS_purple_grin_*.txt')
    render_icons(source, finishes=FINISHES, preview='AK47_PurpleGrin.png')
    ctx = moderngl.create_standalone_context()
    meshes = load_meshes(source, 'weapons/firearms/M16A2.fbx')
    magazines = load_meshes(source, 'weapons/magazines/assault_rifles.fbx')
    parts = ('M16A2_BODY', 'M16A2_BOLT')
    body_base = Image.open(source/'textures'/f'{TEXTURE}.png').convert('RGBA').resize((1024, 1024), Image.Resampling.LANCZOS)
    mag_base = Image.open(source/'textures'/MAG_TEXTURE).convert('RGBA').resize((512, 512), Image.Resampling.LANCZOS)
    body = bake(ctx, body_base, meshes, paint=M16_PAINT, parts=parts)
    mag = bake(ctx, mag_base, magazines, paint=M16_PAINT, parts=(None, None, MAGAZINE))
    target = MEDIA/'textures/WSS'/FINISH
    target.mkdir(parents=True, exist_ok=True)
    body.save(target/f'{MODEL}.png')
    mag.save(target/f'{MAGAZINE}.png')
    write_m16_scripts(source)
    preview(ctx, body, meshes, magazines[MAGAZINE], mag, finish=FINISH, weapon=MODEL, parts=parts, center=0.14, scale=2.95)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source_media', type=Path)
    create(parser.parse_args().source_media)
