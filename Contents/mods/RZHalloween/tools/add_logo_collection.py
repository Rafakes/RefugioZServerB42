"""Create separate Refugio Z logo variants; preserve the original style collection."""
import json
import re
import uuid
from pathlib import Path
import xml.etree.ElementTree as ET

root=Path(__file__).resolve().parents[1];media=root/'42/media'
destination=media/'scripts/clothing/logo_collection.txt'
assert not destination.exists(),'Logo collection already registered'
specs=json.loads((root/'tools/style_collection.json').read_text())
source=(media/'scripts/clothing/style_collection.txt').read_text()
guids=ET.parse(media/'fileGuidTable.xml')
blocks=[];variants=[]
for spec in specs:
    current=spec['clothingItem'];new='RZHW_Logo'+spec['id']
    block=re.search(r'    item '+current+r'\s*\{[^}]+\}',source)[0]
    for s in sorted(specs,key=lambda s:len(s['clothingItem']),reverse=True):
        block=block.replace(s['clothingItem'],'RZHW_Logo'+s['id'])
    block=re.sub(r'^\s*OnCreate = [^\n]+\n','\n',block,flags=re.M)
    blocks.append(block)
    names=[current]+([current+'_RHand',current+'_LHand'] if spec['isBag'] else [])
    for name in names:
        newname=name.replace(current,new)
        text=(media/f'clothing/clothingItems/{name}.xml').read_text()
        guid=str(uuid.uuid4())
        text=re.sub(r'<m_GUID>[^<]+</m_GUID>',f'<m_GUID>{guid}</m_GUID>',text)
        text=text.replace(current,new)
        (media/f'clothing/clothingItems/{newname}.xml').write_text(text)
        row=ET.SubElement(guids.getroot(),'files')
        ET.SubElement(row,'path').text=f'media/clothing/clothingItems/{newname}.xml'
        ET.SubElement(row,'guid').text=guid
    variant=dict(spec)
    variant.update(id='Logo'+spec['id'],sourceId=spec['id'],clothingItem=new,fullType='RZHalloween.'+new,
                   pt=spec['pt']+' - Refugio Z',en=spec['en']+' - Refugio Z',
                   loot=[[table,round(weight*.6,3)] for table,weight in spec['loot']])
    if spec.get('extra'):variant['extra']='Logo'+spec['extra']
    variants.append(variant)
destination.write_text('module RZHalloween\n{\n'+'\n\n'.join(blocks)+'\n}\n')
ET.indent(guids,space='\t');guids.write(media/'fileGuidTable.xml',encoding='utf8',xml_declaration=True)
for lang in ('EN','PT','PTBR'):
    file=media/f'lua/shared/Translate/{lang}/ItemName.json';data=json.loads(file.read_text(encoding='utf8'))
    data.update({v['fullType']:v['en' if lang=='EN' else 'pt'] for v in variants})
    file.write_text(json.dumps(data,ensure_ascii=False,indent=4)+'\n',encoding='utf8')
loot=media/'lua/server/Items/RZHW_Distributions.lua'
extra='\n'.join(f'    {{ "{table}", "{v["fullType"]}", {weight} }},' for v in variants for table,weight in v['loot'])
loot.write_text(loot.read_text().replace('\n}\n\nfor','\n'+extra+'\n}\n\nfor'))
selection=media/'lua/shared/Definitions/RZHW_ClothingSelection.lua'
text=selection.read_text()
for v in variants:
    if not v.get('slot'):continue
    text=re.sub(r'('+re.escape(v['slot'])+r' = \{ )',lambda m:m[1]+'"'+v['fullType']+'", ',text)
selection.write_text(text)
(root/'tools/logo_collection.json').write_text(json.dumps(variants,indent=2)+'\n')
print('Registered 9 logo variants + hood state, 16 XMLs, translations, loot and character selection.')
