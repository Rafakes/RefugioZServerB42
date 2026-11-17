"""Build additive skull finishes from the established DeadStatic render pipeline.

Run with Python, Pillow, numpy and moderngl. --source-media points at GunsOfMarz
media. GPU baking runs the actual finish GLSL so Viewpoint uses the same design.
"""
from pathlib import Path
import argparse
import json
import re

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / '42.19/media'
FINISHES = {
    'NecroGold': ('necrogold', (0.95, 0.63, 0.15), 'Ouro Necrótico', 'Necro Gold'),
    'SoulFrost': ('soulfrost', (0.18, 0.85, 1.0), 'Alma Glacial', 'Soul Frost'),
    'BloodReign': ('bloodreign', (1.0, 0.08, 0.18), 'Reinado de Sangue', 'Blood Reign'),
}

# Signed-distance skull silhouette: cranium, cheekbones, jaw, sockets and teeth.
# UV-local ornament gives each finish a different motif as well as a palette.
GLSL = r'''
float wssHash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float wssFill(float d) { return 1.0 - smoothstep(-0.008, 0.008, d); }
float wssLine(vec2 p, vec2 a, vec2 b, float w) {
    vec2 v = b-a;
    return wssFill(length(p-a-clamp(dot(p-a,v)/dot(v,v),0.0,1.0)*v)-w);
}
vec3 wssLegendary(vec3 base, vec2 uv) {
    float lum = dot(base, vec3(0.299,0.587,0.114));
    vec2 cell = floor(uv * 8.0);
    vec2 p = fract(uv * 8.0)-0.5;
    float angle = (wssHash(cell)-0.5)*0.32;
    p = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
    float dome = length((p-vec2(0.0,0.055))/vec2(0.225,0.235))-1.0;
    float cheek = length((p-vec2(0.0,-0.075))/vec2(0.245,0.12))-1.0;
    float jaw = max(abs(p.x)-0.145, abs(p.y+0.18)-0.105);
    float skull = wssFill(min(min(dome*0.22,cheek*0.12),jaw));
    vec2 eye = vec2(abs(p.x)-0.096,p.y-0.015);
    eye.y += eye.x*0.28;
    float sockets = wssFill(length(eye/vec2(0.069,0.057))*0.057-0.057);
    float nose = wssFill(max(abs(p.x)*0.9-(p.y+0.16)*0.38,abs(p.y+0.10)-0.047));
    float teeth = wssFill(abs(p.y+0.178)-0.011);
    float gaps = wssFill(abs(fract((p.x+0.145)*17.0)-0.5)*0.059-0.005);
    gaps *= wssFill(max(abs(p.x)-0.133,abs(p.y+0.205)-0.055));
    float bone = skull*(1.0-max(max(sockets,nose),max(teeth,gaps)));
    float halo = wssFill(abs(length(p-vec2(0.0,0.015))-0.365)-0.006);
    float cracks = abs(sin(uv.x*53.0 + sin(uv.y*31.0)*2.7));
    float veins = (1.0-smoothstep(0.015,0.055,cracks))*0.55;
    float grain = wssHash(floor(uv*512.0));
    vec3 accent = ACCENT;
    vec3 metal = METAL;
    vec3 boneColour = BONE;
    float ornament = 0.0;
    ORNAMENT
    float panels = smoothstep(-0.35,0.65,sin(uv.x*19.0-uv.y*27.0));
    vec3 coat = mix(vec3(0.024,0.029,0.042),metal,panels*0.7);
    coat = mix(coat,accent,veins);
    coat = mix(coat,accent,max(halo*0.48,ornament));
    coat = mix(coat,boneColour,bone);
    // Small bright pupils sit within dark sockets, rather than filling the eyes.
    float pupils = wssFill(length(vec2(abs(p.x)-0.096,p.y-0.015))-0.018)*sockets;
    coat = mix(coat,accent,pupils);
    coat *= (0.72+lum*0.38)*(0.96+grain*0.04);
    return clamp(mix(base*0.72,coat,smoothstep(0.025,0.12,lum)),0.0,1.0);
}
'''
ORNAMENTS = {
    'NecroGold': '''// Five-point crown above the gilded skull.
    ornament = wssLine(p,vec2(-0.18,0.27),vec2(-0.16,0.39),0.014);
    ornament = max(ornament,wssLine(p,vec2(-0.16,0.39),vec2(-0.08,0.30),0.014));
    ornament = max(ornament,wssLine(p,vec2(-0.08,0.30),vec2(0.0,0.43),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.0,0.43),vec2(0.08,0.30),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.08,0.30),vec2(0.16,0.39),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.16,0.39),vec2(0.18,0.27),0.014));
    ornament = max(ornament,wssLine(p,vec2(-0.18,0.27),vec2(0.18,0.27),0.016));''',
    'SoulFrost': '''// Angular ice shards radiate around the spectral skull.
    vec2 q = vec2(abs(p.x),abs(p.y));
    ornament = wssLine(q,vec2(0.25,0.21),vec2(0.38,0.36),0.009);
    ornament = max(ornament,wssLine(q,vec2(0.31,0.28),vec2(0.40,0.25),0.008));
    ornament = max(ornament,wssLine(q,vec2(0.31,0.28),vec2(0.28,0.39),0.008));
    bone *= 0.86+0.14*sin(p.y*65.0);''',
    'BloodReign': '''// Swept horns and blood drops, with a broken halo.
    vec2 q = vec2(abs(p.x),p.y);
    ornament = wssLine(q,vec2(0.17,0.20),vec2(0.30,0.27),0.023);
    ornament = max(ornament,wssLine(q,vec2(0.30,0.27),vec2(0.32,0.41),0.013));
    ornament = max(ornament,wssLine(q,vec2(0.11,-0.29),vec2(0.11,-0.41),0.009));
    halo *= step(0.3,sin(p.x*32.0+p.y*17.0));''',
}
PALETTES = {
    'NecroGold': ('vec3(0.95,0.63,0.15)', 'vec3(0.25,0.15,0.045)', 'vec3(1.0,0.83,0.40)'),
    'SoulFrost': ('vec3(0.18,0.85,1.0)', 'vec3(0.035,0.16,0.26)', 'vec3(0.76,0.94,1.0)'),
    'BloodReign': ('vec3(1.0,0.08,0.18)', 'vec3(0.28,0.025,0.055)', 'vec3(0.94,0.84,0.70)'),
}

def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8')

def function(name):
    text = GLSL.replace('ORNAMENT', ORNAMENTS[name])
    for key, value in zip(('ACCENT','METAL','BONE'), PALETTES[name]):
        text = text.replace(key, value)
    return text

def blocks(text):
    """Extract complete top-level script objects, including nested attachments."""
    result = []
    for match in re.finditer(r'(?m)^\s*(?:model|item)\s+([\w-]+)\s*\{', text):
        start = match.start()
        pos = text.index('{', start)
        depth = 1
        end = pos+1
        while depth:
            depth += (text[end]=='{')-(text[end]=='}')
            end += 1
        result.append((match[1], text[start:end]))
    return result

def build():
    shaders = MEDIA/'shaders'
    for name, (sid, color, pt, en) in FINISHES.items():
        for source in shaders.glob('WSS_DeadStatic*'):
            text = source.read_text(encoding='utf-8')
            if source.suffix == '.frag':
                start = text.index('// Original punk')
                end = text.index('void main()', start)
                text = text[:start]+function(name)+'\n'+text[end:]
                text = text.replace('wssDeadStatic(', 'wssLegendary(')
            write(shaders/source.name.replace('DeadStatic', name), text)
        for source in shaders.glob('WSS_PunkFlash_DeadStatic*'):
            text = source.read_text(encoding='utf-8').replace('vec3(1.0, 0.045, 0.025)', PALETTES[name][0])
            write(shaders/source.name.replace('DeadStatic', name), text)

    # New definitions live in separate scripts; existing skin/model IDs stay intact.
    for source in sorted((MEDIA/'scripts').glob('WSS_*.txt')):
        if 'legendary' in source.name: continue
        selected = [b for ident,b in blocks(source.read_text(encoding='utf-8')) if 'DeadStatic' in ident]
        if not selected: continue
        additions = [b.replace('DeadStatic',name) for name in FINISHES for b in selected]
        write(source.with_name(source.stem.replace('WSS_', 'WSS_legendary_')+'.txt'),
              'module WeaponSkinShop {\n'+ '\n'.join(additions)+'\n}\n')

    path = MEDIA/'lua/shared/WSS/Catalog.lua'
    text = path.read_text(encoding='utf-8')
    if 'id = "necrogold"' not in text:
        pattern = r'(            \{ id = "deadstatic"[^}]+\},)'
        def add(m):
            return m[0]+'\n'+ '\n'.join(m[0].replace('deadstatic',sid).replace('DeadStatic',name)
                                        for name,(sid,*_) in FINISHES.items())
        text, count = re.subn(pattern, add, text)
        assert count > 0
        write(path,text)

    path = MEDIA/'lua/shared/WSS/PunkEffectsData.lua'
    text = path.read_text(encoding='utf-8')
    if '-- Legendary skull finishes' not in text:
        insert = '''-- Legendary skull finishes reuse the validated render/flash projection.
local legendary = { necrogold = "NecroGold", soulfrost = "SoulFrost", bloodreign = "BloodReign" }
for id, suffix in pairs(legendary) do
    data.finishes[id] = true
    for _, parts in pairs(data.parts) do
        if parts.deadstatic then parts[id] = string.gsub(parts.deadstatic, "DeadStatic", suffix) end
    end
    data.flashes[id] = {}
    for base, model in pairs(data.flashes.deadstatic) do
        local target = string.gsub(model, "DeadStatic", suffix)
        data.flashes[id][base] = target
        data.reverseFlashes[target] = true
    end
end
'''
        write(path,text.replace('return data',insert+'return data'))

    path = MEDIA/'lua/client/WSS/PartsData.lua'
    text = path.read_text(encoding='utf-8')
    if 'PunkParts_AA12_NecroGold' not in text:
        lines = [line for line in text.splitlines() if 'DeadStatic' in line]
        insert = '\n'.join(line.replace('DeadStatic',name) for name in FINISHES for line in lines)
        index = text.rfind('    },')
        write(path,text[:index]+insert+'\n'+text[index:])

    path = MEDIA/'lua/client/WSS/Window.lua'
    text = path.read_text(encoding='utf-8')
    if 'necrogold = {' not in text:
        anchor = '    deadstatic = { r = 0.90, g = 0.85, b = 0.80 },'
        new = '\n'.join(f'    {sid} = {{ r = {c[0]}, g = {c[1]}, b = {c[2]} }},' for sid,c,*_ in FINISHES.values())
        text = text.replace(anchor,anchor+'\n'+new)
        anchor = '    deadstatic = { r = 1.00, g = 0.05, b = 0.03, nameKey = "UI_WSS_FxRed" },'
        new = '\n'.join(f'    {sid} = {{ r = {c[0]}, g = {c[1]}, b = {c[2]}, nameKey = "UI_WSS_Fx{name}" }},' for name,(sid,c,*_) in FINISHES.items())
        text = text.replace(anchor,anchor+'\n'+new)
        write(path,text)

    path = MEDIA/'lua/client/WSS/MuzzleLight.lua'
    text = path.read_text(encoding='utf-8')
    if 'necrogold = {' not in text:
        anchor = '    deadstatic = { 1.00, 0.10, 0.06 },'
        new = '\n'.join(f'    {sid} = {{ {c[0]}, {c[1]}, {c[2]} }},' for sid,c,*_ in FINISHES.values())
        write(path,text.replace(anchor,anchor+'\n'+new))
    path = MEDIA/'lua/shared/WSS/Challenges.lua'
    text = path.read_text(encoding='utf-8')
    if 'necrogold =' not in text:
        write(path,text.replace('    mastery = 2000,','    necrogold = 1600, soulfrost = 1750, bloodreign = 1900,\n    mastery = 2000,'))
    for lang in ('PT','PTBR','EN'):
        path = MEDIA/f'lua/shared/Translate/{lang}/UI.json'
        data = json.loads(path.read_text(encoding='utf-8'))
        for name,(_,_,pt,en) in FINISHES.items():
            data['UI_WSS_'+name] = en if lang=='EN' else pt
            data['UI_WSS_Fx'+name] = ({'NecroGold':'Gold','SoulFrost':'Ice blue','BloodReign':'Crimson'} if lang=='EN' else
                                     {'NecroGold':'Dourado','SoulFrost':'Azul glacial','BloodReign':'Carmesim'})[name]
        write(path,json.dumps(data,ensure_ascii=False,indent=2)+'\n')

def bake(source_media, *, finishes=FINISHES, shader_source=function, script_pattern='WSS_legendary*.txt'):
    import moderngl
    import numpy as np
    from PIL import Image
    ctx = moderngl.create_standalone_context()
    vertex = '''#version 330
    in vec2 position; out vec2 uv;
    void main() { uv=position*0.5+0.5; gl_Position=vec4(position,0.0,1.0); }'''
    vertices = ctx.buffer(np.array([-1,-1,1,-1,-1,1,1,1],dtype='f4').tobytes())
    textures = set()
    for source in (MEDIA/'scripts').glob(script_pattern):
        if '_VP' in source.stem: continue
        textures.update(re.findall(r'texture\s*=\s*([^,\s]+)',source.read_text(encoding='utf-8')))
    total = 0
    for name in finishes:
        fragment = '#version 330\nuniform sampler2D Texture; in vec2 uv; out vec4 frag;\n'+shader_source(name)+'''
        void main() { vec4 t=texture(Texture,uv); frag=vec4(wssLegendary(t.rgb,uv),t.a); }'''
        program = ctx.program(vertex_shader=vertex,fragment_shader=fragment)
        vao = ctx.vertex_array(program,[(vertices,'2f','position')])
        for texture in sorted(textures):
            path = source_media/'textures'/f'{texture}.png'
            assert path.exists(), path
            image = Image.open(path).convert('RGBA')
            tex = ctx.texture(image.size,4,image.tobytes())
            tex.filter = (moderngl.NEAREST,moderngl.NEAREST)
            tex.use(0)
            target = ctx.simple_framebuffer(image.size,components=4)
            target.use()
            ctx.viewport = (0,0,*image.size)
            vao.render(moderngl.TRIANGLE_STRIP)
            output = MEDIA/'textures/WSS/VP'/name/(texture.replace('/','_')+'.png')
            output.parent.mkdir(parents=True,exist_ok=True)
            # Row order stays identical on upload/readback: no implicit UV flip.
            result = Image.frombytes('RGBA',image.size,target.read(components=4,alignment=1))
            assert np.array_equal(np.asarray(image)[:,:,3],np.asarray(result)[:,:,3])
            result.save(output)
            target.release(); tex.release()
            total += 1
        vao.release(); program.release()
    print(f'GPU baked {total} textures; alpha and dimensions preserved.')

def render_icons(source_media, *, finishes=FINISHES, labels=None, preview='legendary-skulls-preview.png'):
    """Render the real AK47 mesh with each finish for the shop's sample cards."""
    import assimp_py
    import moderngl
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont
    ctx = moderngl.create_standalone_context()
    scene = assimp_py.import_file(str(source_media/'models_X/weapons/firearms/AK47.fbx'),assimp_py.Process_Triangulate)
    program = ctx.program(vertex_shader='''#version 330
    in vec3 pos; in vec3 normal; in vec2 texcoord;
    out vec2 uv; out float light;
    void main() {
        uv=texcoord;
        vec3 n=normalize(normal);
        light=0.60+0.40*abs(dot(n,normalize(vec3(-1.0,0.3,-0.6))));
        float x=(pos.y-0.1327)*3.10;
        float y=-(pos.z-0.015)*3.10-pos.x*0.50;
        gl_Position=vec4(x,y*3.0,(pos.x+pos.z*0.08)*5.0,1.0);
    }''',fragment_shader='''#version 330
    uniform sampler2D Texture; in vec2 uv; in float light; out vec4 frag;
    void main() { vec4 c=texture(Texture,uv); if(c.a<0.01) discard; frag=vec4(c.rgb*light,c.a); }''')
    meshes = []
    for mesh in scene.meshes:
        v=np.asarray(mesh.vertices).reshape(-1,3)
        n=np.asarray(mesh.normals).reshape(-1,3)
        uv=np.asarray(mesh.texcoords[0]).reshape(-1,2)
        buffer=ctx.buffer(np.hstack((v,n,uv)).astype('f4').tobytes())
        indices=ctx.buffer(np.asarray(mesh.indices,dtype='i4').tobytes())
        meshes.append(ctx.vertex_array(program,[(buffer,'3f 3f 2f','pos','normal','texcoord')],indices))
    sheet=Image.new('RGB',(1200,270*len(finishes)),(15,18,25))
    draw=ImageDraw.Draw(sheet)
    font_path=Path('C:/Windows/Fonts/segoeuib.ttf')
    font=ImageFont.truetype(str(font_path),27)
    small=ImageFont.truetype(str(font_path),18)
    for i,(name,(_,color,pt,en)) in enumerate(finishes.items()):
        target=ctx.simple_framebuffer((1200,400),components=4)
        target.use(); target.clear(0,0,0,0)
        ctx.viewport=(0,0,1200,400)
        ctx.enable(moderngl.DEPTH_TEST)
        image=Image.open(MEDIA/f'textures/WSS/VP/{name}/weapons_firearms_assault_rifles_AK47.png').convert('RGBA')
        tex=ctx.texture(image.size,4,image.transpose(Image.Transpose.FLIP_TOP_BOTTOM).tobytes())
        tex.use(0)
        for mesh in meshes: mesh.render()
        render=Image.frombytes('RGBA',(1200,400),target.read(components=4,alignment=1)).transpose(Image.Transpose.FLIP_TOP_BOTTOM)
        path=MEDIA/f'ui/WSS/AK47_{name}.png'
        render.save(path)
        sheet.paste(render.resize((960,320)),(200,i*270-10),render.resize((960,320)))
        draw.text((35,i*270+28),pt,font=font,fill=tuple(int(v*255) for v in color))
        label=labels[name] if labels else 'LENDÁRIA  /  1.000 zPoints'
        draw.text((35,i*270+70),label,font=small,fill=(175,184,201))
        target.release(); tex.release()
    output=ROOT/'output'/preview
    output.parent.mkdir(parents=True,exist_ok=True)
    sheet.save(output)
    print('Rendered AK47 shop samples and collection preview.')

def register_legendary_icons():
    path=MEDIA/'lua/client/WSS/Window.lua'
    text=path.read_text(encoding='utf-8')
    if 'necrogold = "NecroGold"' not in text:
        anchor='    acidgrin = "AcidGrin", pinkriot = "PinkRiot", deadstatic = "DeadStatic",'
        write(path,text.replace(anchor,anchor+'\n    necrogold = "NecroGold", soulfrost = "SoulFrost", bloodreign = "BloodReign",'))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source-media',type=Path)
    parser.add_argument('--render-icons',action='store_true')
    args = parser.parse_args()
    build()
    if args.source_media: bake(args.source_media)
    if args.render_icons:
        assert args.source_media, '--render-icons requires --source-media'
        render_icons(args.source_media)
        register_legendary_icons()
    print('Legendary skull definitions generated.')
