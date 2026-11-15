"""Check catalog, render templates, translations and actual GLSL programs."""
import json
import re
from pathlib import Path
from lupa import LuaRuntime
import moderngl
from build_legendary import MEDIA, FINISHES, blocks

lua = LuaRuntime(unpack_returned_tuples=True)
for path in (MEDIA/'lua').rglob('*.lua'):
    lua.execute('assert(load(...))',path.read_text(encoding='utf-8'))
lua.execute('package.preload["WeaponSystems/Utils/StatsFactory"] = function() return {} end')
for module in ('PunkEffectsData','PunkEffects','Catalog','Challenges'):
    source=(MEDIA/f'lua/shared/WSS/{module}.lua').read_text(encoding='utf-8')
    result=lua.execute(source)
    lua.globals().package.loaded['WSS/'+module]=result
catalog=lua.globals().WeaponSkinShop.catalog
fx=lua.globals().package.loaded['WSS/PunkEffectsData']
parts=lua.execute((MEDIA/'lua/client/WSS/PartsData.lua').read_text(encoding='utf-8'))
models={}
items={}
for path in (MEDIA/'scripts').glob('*.txt'):
    for name,block in blocks(path.read_text(encoding='utf-8')):
        table=items if re.search(r'\bitem\s+'+name+r'\b',block) else models
        assert name not in table, f'duplicate script {name}'
        table[name]=block
count=0
for full_type,entry in catalog.items():
    ids=set()
    for _,skin in entry.skins.items():
        assert skin.id not in ids, (full_type,skin.id)
        ids.add(skin.id)
        if skin.id not in [f[0] for f in FINISHES.values()]: continue
        model=skin.model.split('.',1)[1]
        assert model in models and model+'_VP' in models,model
        assert skin.price==1000
        for lang in ('PT','PTBR','EN'):
            translations=json.loads((MEDIA/f'lua/shared/Translate/{lang}/UI.json').read_text(encoding='utf-8'))
            assert translations[skin.nameKey]
        template=fx.parts[full_type][skin.id]
        assert template.split('.',1)[1] in items
        assert template.split('.',1)[1]+'_VP' in items
        assert parts.templates[template],template
        for _,target in parts.templates[template].models.items():
            name=target.split('.',1)[1]
            if target.startswith('WeaponSkinShop.'):
                assert name in models and name+'_VP' in models,(template,target)
        assert fx.finishes[skin.id]
        for _,target in fx.flashes[skin.id].items():
            assert target.split('.',1)[1] in models
            assert fx.reverseFlashes[target]
        count+=1
    assert set(f[0] for f in FINISHES.values()).issubset(ids)

for name,block in models.items():
    if not any(finish in name for finish in FINISHES): continue
    texture=re.search(r'texture\s*=\s*([^,\s]+)',block)
    if texture and texture[1].startswith('WSS/'):
        assert (MEDIA/'textures'/f'{texture[1]}.png').exists(),texture[1]

ctx=moderngl.create_standalone_context()
game=Path('C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid/media/shaders')
def expand(source, seen, parent=game):
    def include(match):
        path=parent/(match[1]+'.glsl')
        if not path.exists(): path=game/(match[1]+'.glsl')
        if path in seen: return ''
        seen.add(path)
        text=re.sub(r'^#version[^\n]*','',path.read_text(encoding='utf-8'),flags=re.M)
        return expand(text,seen,path.parent)
    return re.sub(r'#include\s+"([^"]+)"',include,source)
programs=0
for name in FINISHES:
    for family in ('WSS_'+name,'WSS_PunkFlash_'+name):
        for variant in ('','_static','_instanced','_static_instanced'):
            vertex=(MEDIA/'shaders'/f'{family}{variant}.vert').read_text(encoding='utf-8')
            suffix='_instanced' if 'instanced' in variant else ''
            fragment=(MEDIA/'shaders'/f'{family}{suffix}.frag').read_text(encoding='utf-8')
            ctx.program(vertex_shader=expand(vertex,set()),fragment_shader=expand(fragment,set())).release()
            programs+=1
print(f'OK: {count} new catalog entries, {programs} GPU-linked shader programs, all Lua syntax, models, templates, translations and baked texture references.')
