"""Paint the GunsOfMarz M4A1 UV atlas and render a shop preview."""
import argparse
from pathlib import Path

import assimp_py
import moderngl
import numpy as np
from PIL import Image

from build_legendary import MEDIA, blocks, write

FINISH = 'SeafoamStrike'
MODEL_TEXTURE = f'WSS/{FINISH}/M4A1'
M4_TEXTURE = 'weapons/firearms/assault_rifles/M4A1.png'
MAG_TEXTURE = 'weapons/magazines/assault_rifles/556x45Magazine30_STANAG.png'
BODY_PARTS = ('M4A1_BODY', 'M4A1_BOLT', 'M4A1_STOCK')
MAGAZINE = '556x45Magazine30_STANAG'

PAINT = '''#version 330
uniform sampler2D original;
uniform int part;
in vec2 uv;
in vec3 point;
out vec4 color;

float band(float x, float low, float high) {
    return smoothstep(low-0.0007, low+0.0007, x) * (1.0-smoothstep(high-0.0007, high+0.0007, x));
}

void main() {
    vec4 base = texture(original, uv);
    float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
    float run = point.y;
    float height = -point.z;
    float diagonal = run + height*0.63;
    vec3 mint = vec3(0.50, 0.78, 0.71);
    vec3 sea = vec3(0.19, 0.40, 0.37);
    vec3 cream = vec3(0.82, 0.92, 0.80);
    vec3 red = vec3(0.98, 0.16, 0.12);
    vec3 graphite = vec3(0.21, 0.25, 0.24);
    float pinstripe = band(fract(diagonal*155.0)*0.04, 0.003, 0.014);
    float oblique = band(diagonal, 0.037, 0.107);
    vec3 receiver = mix(mint, sea, oblique * (0.53 + 0.27*pinstripe));
    receiver = mix(receiver, cream, band(diagonal, 0.107, 0.132)*0.82);
    float marks = max(band(diagonal, 0.058, 0.063), max(band(diagonal, 0.075, 0.082), band(diagonal, 0.094, 0.102)));
    receiver = mix(receiver, red, marks*band(height, -0.007, 0.023));

    vec3 paint = graphite;
    float amount = 0.85;
    if (part == 2) {
        float shell = band(run, -0.149, -0.049);
        float stockStripe = band(fract(diagonal*120.0)*0.04, 0.008, 0.020);
        vec3 stock = mix(red, vec3(0.60, 0.07, 0.07), stockStripe*0.64);
        paint = mix(graphite, stock, shell);
        paint = mix(paint, sea, band(run, -0.147, -0.137)*band(height, -0.041, 0.007));
    } else if (part == 1) {
        amount = 0.30;
    } else {
        float body = band(run, -0.014, 0.156) * smoothstep(-0.014, -0.005, height);
        paint = mix(paint, receiver, body);
        float guard = band(run, 0.154, 0.269) * band(height, 0.007, 0.056);
        float rails = band(height, 0.008, 0.016) + band(height, 0.048, 0.054);
        float ribs = band(fract(run*118.0)*0.04, 0.003, 0.006);
        vec3 handguard = mix(red, vec3(0.51, 0.10, 0.08), ribs*0.48);
        handguard = mix(handguard, sea, min(rails, 1.0)*0.88);
        paint = mix(paint, handguard, guard);
        paint = mix(paint, sea, band(run, 0.270, 0.285)*smoothstep(0.027, 0.034, height));
        amount = mix(0.46, 0.97, max(guard, body));
    }
    paint *= 0.70 + luma*0.86;
    float wear = smoothstep(0.54, 0.88, luma)*0.28;
    color = vec4(mix(base.rgb, paint, amount*(1.0-wear)), 1.0);
}
'''


def load_meshes(source, file):
    scene = assimp_py.import_file(str(source/'models_X'/file), assimp_py.Process_Triangulate)
    return {mesh.name: mesh for mesh in scene.meshes}


def draw_mesh(ctx, program, mesh, offset=(0, 0, 0)):
    position = np.asarray(mesh.vertices).reshape(-1, 3) + offset
    uv = np.asarray(mesh.texcoords[0]).reshape(-1, 2)
    normals = np.asarray(mesh.normals).reshape(-1, 3)
    buffers = [(ctx.buffer(np.hstack((position, uv)).astype('f4').tobytes()), '3f 2f', 'position', 'texcoord')]
    if 'normal' in program:
        buffers.append((ctx.buffer(normals.astype('f4').tobytes()), '3f', 'normal'))
    indices = ctx.buffer(np.asarray(mesh.indices, dtype='i4').tobytes())
    vao = ctx.vertex_array(program, buffers, indices)
    vao.render()
    vao.release()
    indices.release()
    for buffer, *_ in buffers:
        buffer.release()


def upload(ctx, image):
    texture = ctx.texture(image.size, 4, image.transpose(Image.Transpose.FLIP_TOP_BOTTOM).tobytes())
    texture.use()
    return texture


def read_image(frame):
    return Image.frombytes('RGBA', frame.size, frame.read(components=4, alignment=1)).transpose(Image.Transpose.FLIP_TOP_BOTTOM)


def bake(ctx, base, meshes, *, paint=PAINT, parts=BODY_PARTS):
    program = ctx.program(vertex_shader='''#version 330
    in vec3 position; in vec2 texcoord;
    out vec2 uv; out vec3 point;
    void main() { uv = texcoord; point = position; gl_Position = vec4(uv*2.0-1.0, 0.0, 1.0); }
    ''', fragment_shader=paint)
    frame = ctx.simple_framebuffer(base.size, components=4)
    frame.use()
    ctx.disable(moderngl.DEPTH_TEST)
    frame.clear(0, 0, 0, 0)
    texture = upload(ctx, base)
    for part, name in enumerate(parts):
        if name is None: continue
        program['part'] = part
        draw_mesh(ctx, program, meshes[name])
    pixels = np.array(read_image(frame))
    painted = pixels[:, :, 3] != 0
    # Extend each painted UV edge into its empty padding for bilinear filtering.
    for _ in range(4):
        uncovered = ~painted
        for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            take = uncovered & np.roll(painted, (dy, dx), axis=(0, 1))
            pixels[take] = np.roll(pixels, (dy, dx), axis=(0, 1))[take]
            uncovered[take] = False
        painted = ~uncovered
    result = np.array(base)
    result[painted, :3] = pixels[painted, :3]
    texture.release()
    frame.release()
    program.release()
    return Image.fromarray(result)


def preview(ctx, painted, meshes, magazine, magazine_texture, *, finish=FINISH,
            weapon='M4A1', parts=BODY_PARTS, center=0.102, scale=3.20):
    program = ctx.program(vertex_shader='''#version 330
    in vec3 position; in vec2 texcoord; in vec3 normal;
    out vec2 uv; out float light;
    uniform float center; uniform float scale;
    void main() {
        uv = texcoord;
        vec3 n = normalize(normal);
        light = 0.67 + 0.33*abs(dot(n, normalize(vec3(1.0, 0.16, -0.67))));
        float x = -(position.y-center)*scale + position.x*0.7;
        float y = (-position.z+0.016 + x*0.033)*7.68;
        gl_Position = vec4(x, y, (-position.x+position.z*0.24)*4.0, 1.0);
    }''', fragment_shader='''#version 330
    uniform sampler2D atlas; in vec2 uv; in float light; out vec4 color;
    void main() { vec4 texel = texture(atlas, uv); if (texel.a < 0.01) discard; color=vec4(texel.rgb*light,texel.a); }
    ''')
    program['center'] = center
    program['scale'] = scale
    frame = ctx.simple_framebuffer((1440, 600), components=4)
    frame.use()
    frame.clear(0, 0, 0, 0)
    ctx.enable(moderngl.DEPTH_TEST)
    texture = upload(ctx, painted)
    for name in parts:
        draw_mesh(ctx, program, meshes[name])
    mag = upload(ctx, magazine_texture)
    draw_mesh(ctx, program, magazine, (0.0, 0.1015, -0.0144))
    rendered = read_image(frame)
    # Crop to the silhouette for the fallback shop card.
    icon = rendered.crop(rendered.getbbox())
    icon.save(MEDIA/f'ui/WSS/{weapon}_{finish}.png')
    background = Image.new('RGB', (1440, 600), (19, 24, 29))
    background.paste(rendered, (0, 0), rendered)
    output = MEDIA.parents[1]/'output'/f'{weapon}_{finish}.png'
    output.parent.mkdir(exist_ok=True)
    background.save(output)
    mag.release()
    texture.release()
    frame.release()
    program.release()
    return icon


def build_scripts(source, *, finish=FINISH, painted_magazine=False):
    scripts = MEDIA/'scripts'
    marz = source/'scripts/MarzWeapons'
    models = dict(blocks((marz/'models/weapons/assault_rifles.txt').read_text(encoding='utf-8')))
    weapon = dict(blocks((marz/'items/weapons/assault_rifles.txt').read_text(encoding='utf-8')))['M4A1']
    bolt_name = f'PunkPart_M4A1_BOLT_{finish}'
    stock_name = f'M4A1_STOCK_{finish}'
    definitions = []
    for old, new in (('M4A1', f'M4A1_{finish}'), ('M4A1_BOLT', bolt_name), ('M4A1_STOCK', stock_name)):
        definition = models[old].replace(f'model {old} {{', f'model {new} {{', 1)
        definitions.append(definition.replace(M4_TEXTURE.removesuffix('.png'), f'WSS/{finish}/M4A1'))
    if painted_magazine:
        magazines = dict(blocks((marz/'models/ammunition/assault_rifles_magazines.txt').read_text(encoding='utf-8')))
        magazine = magazines[MAGAZINE].replace(f'model {MAGAZINE} {{', f'model {MAGAZINE}_{finish} {{', 1)
        definitions.append(magazine.replace(MAG_TEXTURE.removesuffix('.png'), f'WSS/{finish}/{MAGAZINE}'))
    parts = []
    for line in weapon.splitlines():
        if not line.lstrip().startswith('ModelWeaponPart'): continue
        part = line.split('=', 1)[1].strip()
        part = part.replace(' MarzGuns.M4A1_BOLT ', f' WeaponSkinShop.{bolt_name} ')
        part = part.replace(' MarzGuns.M4A1_STOCK ', f' WeaponSkinShop.{stock_name} ')
        if painted_magazine:
            part = part.replace(f' MarzGuns.{MAGAZINE} ', f' WeaponSkinShop.{MAGAZINE}_{finish} ')
        parts.append(f'        ModelWeaponPart = {part}')
    part_lines = '\n'.join(parts)
    template = f'''    item PunkParts_M4A1_{finish} {{
        ItemType = base:weapon,
        DisplayCategory = WSS_RenderTemplate,
        Weight = 0.0,
{part_lines}
    }}'''
    write(scripts/f'WSS_{finish}.txt', 'module WeaponSkinShop {\n'+'\n'.join([*definitions, template])+'\n}\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source_media', type=Path, help='GunsOfMarz versioned media directory')
    args = parser.parse_args()
    src = args.source_media
    ctx = moderngl.create_standalone_context()
    meshes = load_meshes(src, 'weapons/firearms/M4A1.fbx')
    base = Image.open(src/'textures'/M4_TEXTURE).convert('RGBA').resize((1024, 1024), Image.Resampling.LANCZOS)
    painted = bake(ctx, base, meshes)
    destination = MEDIA/'textures'/f'{MODEL_TEXTURE}.png'
    destination.parent.mkdir(parents=True, exist_ok=True)
    painted.save(destination)
    magazine = load_meshes(src, 'weapons/magazines/assault_rifles.fbx')['556x45Magazine30_STANAG']
    preview(ctx, painted, meshes, magazine, Image.open(src/'textures'/MAG_TEXTURE).convert('RGBA'))
    build_scripts(src)
