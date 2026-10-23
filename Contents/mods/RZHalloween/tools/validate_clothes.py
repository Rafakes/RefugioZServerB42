"""Check item registrations and vanilla dependencies without launching PZ."""
import json
import re
import sys
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(__file__).resolve().parents[1]
media = root / '42/media'
game = Path(sys.argv[1])
items = '\n'.join(p.read_text() for p in (media / 'scripts/clothing').glob('*.txt'))
names = re.findall(r'\bitem\s+(RZHW_\w+)', items)
assert len(names) == len(set(names)) == 41
table = ET.parse(media / 'fileGuidTable.xml').getroot()
registered = {e.findtext('path'): e.findtext('guid') for e in table.findall('files')}
assert len(set(registered.values())) == len(registered)
translations = [json.loads((media / f'lua/shared/Translate/{lang}/ItemName.json').read_text()) for lang in ('EN', 'PT', 'PTBR')]
for name in names:
    relative = f'media/clothing/clothingItems/{name}.xml'
    xml = ET.parse(root / '42' / relative).getroot()
    assert registered[relative] == xml.findtext('m_GUID'), name
    assert all(f'RZHalloween.{name}' in t for t in translations), name
    for tag in ('textureChoices', 'm_BaseTextures'):
        for texture in xml.findall(tag):
            texture_path = Path(texture.text.replace('\\', '/')).with_suffix('.png')
            assert (media / 'textures' / texture_path).exists() or (game / 'textures' / texture_path).exists(), texture.text

loot = (media / 'lua/server/Items/RZHW_Distributions.lua').read_text()
selection = (media / 'lua/shared/Definitions/RZHW_ClothingSelection.lua').read_text()
vanilla_loot = (game / 'lua/server/Items/ProceduralDistributions.lua').read_text()
for name in ('RZHW_ButcherApron', 'RZHW_HauntedPatientGown', 'RZHW_SlasherCoveralls'):
    assert selection.count(f'RZHalloween.{name}') == 2, name
    matches = re.findall(r'\{\s*"([^"]+)",\s*"RZHalloween\.' + name + r'",\s*([\d.]+)\s*\}', loot)
    assert len(matches) == 3, name
    for distribution, weight in matches:
        assert re.search(r'\b' + distribution + r'\s*=', vanilla_loot), distribution
        assert float(weight) > 0
    xml = ET.parse(media / f'clothing/clothingItems/{name}.xml').getroot()
    assert xml.findtext('m_AllowRandomTint') == 'false'
print('PASS: 41 item states (38 pieces); unique IDs/GUIDs; XML, texture and translation references; loot and character selection.')

# Equipped pumpkin uses a mod-local mesh, following vanilla static clothing paths.
pumpkin = ET.parse(media / 'clothing/clothingItems/RZHW_PumpkinHead.xml').getroot()
for tag in ('m_MaleModel', 'm_FemaleModel'):
    model = pumpkin.findtext(tag)
    assert model == r'static\clothes\RZHW_PumpkinHead_HeadAligned', (tag, model)
    mesh = media / 'models_X' / Path(model.replace('\\', '/')).with_suffix('.x')
    assert mesh.is_file(), mesh
    assert mesh.read_text().startswith('xof 0303txt 0032'), mesh
    assert 'MeshTextureCoords' in mesh.read_text() and 'MeshNormals' in mesh.read_text()
assert pumpkin.findtext('m_Static') == 'true'
assert pumpkin.findtext('m_AttachBone') == 'Bip01_Head'
assert pumpkin.findtext('m_HatCategory') == 'nohair'
off = ET.parse(media / 'clothing/clothingItems/RZHW_PumpkinHeadOff.xml').getroot()
assert pumpkin.findtext('shader') == 'RZHW_PumpkinGlow'
assert off.find('shader') is None
for tag in ('m_MaleModel','m_FemaleModel','textureChoices','m_AttachBone','m_HatCategory'):
    assert pumpkin.findtext(tag) == off.findtext(tag)
for state, target, option in (('RZHW_PumpkinHead','RZHW_PumpkinHeadOff','RZHW_TurnOffPumpkin'),
                              ('RZHW_PumpkinHeadOff','RZHW_PumpkinHead','RZHW_TurnOnPumpkin')):
    block=re.search(r'item '+state+r'\s*\{([^}]+)',items)[1]
    assert 'ClothingItemExtra = RZHalloween.'+target+',' in block
    assert 'ClothingItemExtraOption = '+option+',' in block
    for lang in ('EN','PT','PTBR'):
        labels=json.loads((media/f'lua/shared/Translate/{lang}/ContextMenu.json').read_text(encoding='utf-8'))
        assert labels['ContextMenu_'+option]
print('PASS: reciprocal vanilla light menu actions, translated labels, same mesh and unlit shader variant.')
print('PASS: aligned pumpkin .x mesh resolves for both sexes; UVs, normals, hair hiding and head attachment present.')

# Validate syntax through the same native importer as PZ, when installed locally.
if (game.parent / 'jassimp64.dll').exists():
    subprocess.run([sys.executable, str(root / 'tools/check_model_import.py'), str(game.parent), str(mesh)], check=True)
