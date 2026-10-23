"""Register off/on clothing variants using vanilla ISClothingExtraAction."""
from pathlib import Path
import json
import re
import uuid

media=Path(__file__).resolve().parents[1]/'42/media'
itemfile=media/'scripts/clothing/halloween_items.txt'
script=itemfile.read_text()
assert 'item RZHW_PumpkinHeadOff' not in script, 'Switch already registered'
match=re.search(r'    item RZHW_PumpkinHead\s*\{[^}]+\}',script)
original=match[0]
on=original.replace('        ClothingItem = RZHW_PumpkinHead,',
    '        ClothingItem = RZHW_PumpkinHead,\n        ClothingItemExtra = RZHalloween.RZHW_PumpkinHeadOff,\n        ClothingItemExtraOption = RZHW_TurnOffPumpkin,')
off=original.replace('item RZHW_PumpkinHead','item RZHW_PumpkinHeadOff').replace(
    '        ClothingItem = RZHW_PumpkinHead,',
    '        ClothingItem = RZHW_PumpkinHeadOff,\n        ClothingItemExtra = RZHalloween.RZHW_PumpkinHead,\n        ClothingItemExtraOption = RZHW_TurnOnPumpkin,')
itemfile.write_text(script[:match.start()]+on+'\n\n'+off+script[match.end():])

guid=str(uuid.uuid4())
xml=(media/'clothing/clothingItems/RZHW_PumpkinHead.xml').read_text()
xml=re.sub(r'<m_GUID>[^<]+</m_GUID>',f'<m_GUID>{guid}</m_GUID>',xml)
xml=re.sub(r'\s*<shader>[^<]+</shader>','',xml)
(media/'clothing/clothingItems/RZHW_PumpkinHeadOff.xml').write_text(xml)
table=media/'fileGuidTable.xml'
table.write_text(table.read_text().replace('</fileGuidTable>',
    f'\t<files>\n\t\t<path>media/clothing/clothingItems/RZHW_PumpkinHeadOff.xml</path>\n\t\t<guid>{guid}</guid>\n\t</files>\n</fileGuidTable>'))
for lang in ('EN','PT','PTBR'):
    directory=media/f'lua/shared/Translate/{lang}'
    names=directory/'ItemName.json'
    data=json.loads(names.read_text())
    data['RZHalloween.RZHW_PumpkinHeadOff']='Pumpkin Head (Unlit)' if lang=='EN' else 'Cabeca de Abobora (Apagada)'
    names.write_text(json.dumps(data,indent=4,ensure_ascii=False)+'\n')
    context=directory/'ContextMenu.json'
    data=json.loads(context.read_text()) if context.exists() else {}
    data.update({'ContextMenu_RZHW_TurnOffPumpkin':'Turn off pumpkin light' if lang=='EN' else 'Desligar luz da abóbora',
                 'ContextMenu_RZHW_TurnOnPumpkin':'Turn on pumpkin light' if lang=='EN' else 'Ligar luz da abóbora'})
    context.write_text(json.dumps(data,indent=4,ensure_ascii=False)+'\n',encoding='utf-8')
print('Registered vanilla pumpkin off/on menu actions, unlit model variant and EN/PT/PTBR translations.')
