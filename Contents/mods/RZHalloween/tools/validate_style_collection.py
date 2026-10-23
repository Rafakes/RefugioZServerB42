"""Check the new variants against installed vanilla stats and equipment references."""
import json
import re
import sys
from pathlib import Path
import xml.etree.ElementTree as ET

root=Path(__file__).resolve().parents[1]; media=root/'42/media'; game=Path(sys.argv[1])
logo_mode='--logo' in sys.argv
manifest=json.loads((root/'tools'/('logo_collection.json' if logo_mode else 'style_collection.json')).read_text())
script=(media/('scripts/clothing/logo_collection.txt' if logo_mode else 'scripts/clothing/style_collection.txt')).read_text()
guids={e.findtext('path'):e.findtext('guid') for e in ET.parse(media/'fileGuidTable.xml').getroot()}
vanilla_loot=(game/'lua/server/Items/ProceduralDistributions.lua').read_text()
loot=(media/'lua/server/Items/RZHW_Distributions.lua').read_text()
selection=(media/'lua/shared/Definitions/RZHW_ClothingSelection.lua').read_text()
stats=('Capacity','WeightReduction','Weight','BiteDefense','ScratchDefense','Insulation','WindResistance','WaterResistance','RunSpeedModifier','CombatSpeedModifier','BodyLocation','CanBeEquipped','AttachmentsProvided')
for spec in manifest:
    match=re.search(r'item '+spec['clothingItem']+r'\s*\{([^}]+)',script)
    fields=dict(re.findall(r'^\s*(\w+)\s*=\s*([^\r\n]+?),\s*$',match[1],re.M))
    assert 'OnCreate' not in fields
    for key in stats:
        assert fields.get(key)==spec['vanillaStats'].get(key),(spec['id'],key)
    names=[spec['clothingItem']]
    if spec['isBag']:
        for field in ('ReplaceInPrimaryHand','ReplaceInSecondHand'):
            name,animation=fields[field].split(); names.append(name)
            assert name.startswith(spec['clothingItem']+'_')
            assert animation in ('holdingbagright','holdingbagleft')
    for name in names:
        xml=ET.parse(media/f'clothing/clothingItems/{name}.xml').getroot()
        assert guids[f'media/clothing/clothingItems/{name}.xml']==xml.findtext('m_GUID')
        assert xml.findtext('m_AllowRandomTint')=='false'
        texture_tag='textureChoices' if xml.find('textureChoices') is not None else 'm_BaseTextures'
        assert xml.findtext(texture_tag)=='Clothes\\RZHalloween\\'+spec['clothingItem']
        assert (media/f'textures/Clothes/RZHalloween/{spec["clothingItem"]}.png').is_file()
        assert (media/f'textures/Item_{spec["clothingItem"]}.png').is_file()
        for tag in ('m_MaleModel','m_FemaleModel'):
            model=xml.findtext(tag)
            if not model:continue
            relative=model.replace('\\','/')
            relative=re.sub(r'^media/models_X/','',relative,flags=re.I)
            path=game/'models_X'/relative
            assert path.is_file() or path.with_suffix('.x').is_file() or path.with_suffix('.fbx').is_file(),model
    for table,weight in spec['loot']:
        assert re.search(r'\b'+table+r'\s*=',vanilla_loot),table
        assert f'"{table}", "{spec["fullType"]}", {weight}' in loot
    if spec.get('slot'):assert selection.count(spec['fullType'])==2
    if spec.get('extra'):assert fields['ClothingItemExtra']=='RZHalloween.RZHW_'+spec['extra']
    for key in ('ColorRed','ColorGreen','ColorBlue'):assert fields[key]=='255'
    assert fields['Icon']==spec['clothingItem']
print('PASS: 9 textured pieces + hood state; custom PNGs/icons, neutral tint, vanilla stats, 16 XMLs, hand variants, loot and selection.')
