"""Build the tactical camo shaders, PZ scripts, Viewpoint textures and shop renders."""
import argparse
from pathlib import Path

from build_legendary import MEDIA, bake, blocks, render_icons, write

FINISHES = {
    'DesertDigital': ('desertdigital', (0.82, 0.68, 0.46), 'Deserto Digital', 'Desert Digital'),
    'RedTiger': ('redtiger', (0.91, 0.27, 0.31), 'Tigre Vermelho', 'Red Tiger'),
    'BlueDamascus': ('bluedamascus', (0.53, 0.67, 1.0), 'Damasco Azul', 'Blue Damascus'),
}

HASH = '''
float wssHash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
'''

PATTERNS = {
    'DesertDigital': '''
    // Align blended clusters to a coarse pixel grid for authentic stepped edges.
    vec2 pixel = floor(uv * 80.0);
    vec2 cluster = floor(pixel / 6.0);
    vec2 local = fract(pixel / 6.0);
    float largePatch = mix(wssHash(cluster), wssHash(cluster + vec2(1.0, 0.0)), local.x);
    float nextPatch = mix(wssHash(cluster + vec2(0.0, 1.0)), wssHash(cluster + 1.0), local.x);
    float pattern = mix(largePatch, nextPatch, local.y) * 0.85 + wssHash(pixel) * 0.15;
    vec3 paint = vec3(0.77, 0.64, 0.44);
    if (pattern < 0.41) paint = vec3(0.52, 0.41, 0.28);
    if (pattern < 0.28) paint = vec3(0.27, 0.22, 0.17);
    if (pattern > 0.63) paint = vec3(0.91, 0.81, 0.61);
    ''',
    'RedTiger': '''
    // Warped bands with branching pointed breaks and a narrow vermilion edge.
    vec2 p = uv * 17.0;
    float flow = p.x + p.y * 0.64 + sin(p.y * 1.43) * 0.76 + sin(p.x * 1.68 + p.y * 0.93) * 0.27;
    float stripe = abs(fract(flow) - 0.5);
    float width = 0.16 + sin(p.y * 1.28 + p.x * 0.53) * 0.075;
    float fork = abs(fract(flow + 0.14 + 0.12 * cos(p.y * 1.36)) - 0.5);
    float fur = min(stripe - width, max(fork - 0.035, sin(p.y * 1.36) * 0.21));
    vec3 paint = mix(vec3(0.095, 0.034, 0.043), vec3(0.82, 0.095, 0.125), 1.0-smoothstep(-0.019, 0.022, fur));
    paint = mix(paint, vec3(1.0, 0.27, 0.19), (1.0-smoothstep(0.01, 0.045, abs(fur))) * 0.38);
    ''',
    'BlueDamascus': '''
    // Alternating ribbons follow warped contours in two intersecting layers.
    vec2 p = uv * 24.0;
    float fold = sin(p.x * 0.91 + sin(p.y * 0.67) * 1.2) * 0.72
                 + sin(p.y * 0.91 - p.x * 0.53) * 0.38;
    float flow = p.x * 0.62 + p.y * 0.99 + fold * 2.15;
    float band = 0.5 + 0.5 * sin(flow * 4.8);
    float narrow = smoothstep(0.64, 0.94, band);
    float light = 0.5 + 0.5 * sin(p.y * 0.41 + p.x * 0.55 + fold);
    vec3 steel = mix(vec3(0.075, 0.20, 0.41), vec3(0.27, 0.15, 0.40), light);
    vec3 edge = mix(vec3(0.40, 0.81, 0.89), vec3(0.88, 0.66, 1.0), light);
    vec3 paint = mix(steel, edge, band * 0.32 + narrow * 0.54);
    ''',
}


def shader_source(name):
    return HASH + '''
vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base, vec3(0.299, 0.587, 0.114));
''' + PATTERNS[name] + '''
    // Keep baked recesses, wear and light from the original diffuse map.
    float shade = 0.58 + 0.65 * luma;
    float grit = wssHash(floor(uv * 448.0));
    paint *= shade * (0.92 + 0.08 * grit);
    float coverage = smoothstep(0.019, 0.115, luma);
    return clamp(mix(base, paint, coverage * 0.94), 0.0, 1.0);
}
'''


def build(*, finishes=FINISHES, paint=shader_source, prefix='camo', exclude=()):
    shaders = MEDIA/'shaders'
    for source in shaders.glob('WSS_DeadStatic*'):
        original = source.read_text(encoding='utf-8')
        for name in finishes:
            text = original
            if source.suffix == '.frag':
                start = text.index('// Original punk')
                end = text.index('void main()', start)
                text = text[:start] + paint(name) + '\n' + text[end:]
                text = text.replace('wssDeadStatic(', 'wssLegendary(')
            write(shaders/source.name.replace('DeadStatic', name), text)

    for family in ('models', 'punk_effect_models', 'punk_render_templates'):
        for variant in ('', '_VP'):
            source = MEDIA/'scripts'/f'WSS_{family}{variant}.txt'
            originals = [block for name, block in blocks(source.read_text(encoding='utf-8'))
                         if 'DeadStatic' in name and not name.startswith('PunkFlash_')
                         and name.removesuffix('_VP') not in exclude]
            definitions = [block.replace('DeadStatic', name) for name in finishes for block in originals]
            write(source.with_name(f'WSS_{prefix}_{family}{variant}.txt'),
                  'module WeaponSkinShop {\n' + '\n'.join(definitions) + '\n}\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source_media', type=Path, help='GunsOfMarz versioned media directory')
    args = parser.parse_args()
    build()
    bake(args.source_media, finishes=FINISHES, shader_source=shader_source, script_pattern='WSS_camo_*.txt')
    render_icons(args.source_media, finishes=FINISHES, preview='tactical-camo-preview.png', labels={
        'DesertDigital': 'RARA  /  500 zPoints', 'RedTiger': 'RARA  /  500 zPoints',
        'BlueDamascus': 'LENDÁRIA  /  1.000 zPoints',
    })
