// Run with Node.js; SHARP_PATH points to an installed sharp package.
// Reuses vanilla UVs/alpha; generated fabric samples supply the painted surface.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const sharp = require(process.env.SHARP_PATH || 'sharp');
const root = path.resolve(__dirname, '..');
const media = path.join(root, '42/media');
const game = process.argv[2];
const generated = process.argv.slice(3);
const pieces = [
 {id:'ButcherApron', base:'Apron_White', texture:'Apron/Apron_White.png', icon:'ApronWhite', slot:'torsoextra', blood:'Apron', model:'Apron_Ground', pt:'Avental de Acougueiro Sinistro', en:'Sinister Butcher Apron', tags:'base:ripclothingcotton;base:noragdoll', stats:{}, crop:[.40,.35,.20,.23], selection:'TorsoExtra'},
 {id:'HauntedPatientGown', base:'Gown_Hospital', texture:'Dress_Textures/HospitalGown.png', icon:'HospitalGown', slot:'longdress', blood:'Trousers;Shirt', model:'HospitalGown_Ground', pt:'Camisola de Paciente Assombrado', en:'Haunted Patient Gown', tags:'base:ripclothingcotton', stats:{Insulation:0.1,WindResistance:0.05}, crop:[.24,.31,.52,.26], selection:'Dress'},
 {id:'SlasherCoveralls', base:'Boilersuit', texture:'BolierSuit/Boilersuit_Grey.png', icon:'BoilerSuitBlue', slot:'boilersuit', blood:'Trousers;Jumper', model:'BoilerSuit_Ground', pt:'Macacao de Slasher', en:'Slasher Coveralls', tags:'base:ripclothingcotton', stats:{Insulation:0.65,RunSpeedModifier:0.9,ScratchDefense:10,WindResistance:0.45}, crop:[.25,.30,.50,.28], selection:'Boilersuit'},
];
const read = p => fs.readFileSync(p,'utf8');
const write = (p,s) => fs.writeFileSync(p,s);
async function main(){
 if (!game || generated.length !== 3) throw Error('Usage: node tools/add_halloween_clothes.cjs GAME_MEDIA APRON_PNG GOWN_PNG COVERALLS_PNG');
 const ids = pieces.map(p=>'RZHW_'+p.id);
 const itemFile=path.join(media,'scripts/clothing/halloween_items.txt');
 if(ids.some(id=>read(itemFile).includes('item '+id))) throw Error('Items already installed; refusing duplicate registration');
 let guidTable=read(path.join(media,'fileGuidTable.xml'));
 let entries='';
 for(let n=0;n<pieces.length;n++){
  const p=pieces[n], id=ids[n];
  const original=await sharp(path.join(game,'textures/Clothes',p.texture)).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  const meta=await sharp(generated[n]).metadata();
  const [cx,cy,cw,ch]=p.crop;
  const fabric=await sharp(generated[n]).extract({left:Math.round(cx*meta.width),top:Math.round(cy*meta.height),width:Math.round(cw*meta.width),height:Math.round(ch*meta.height)}).resize(original.info.width,original.info.height).ensureAlpha().raw().toBuffer();
  const out=Buffer.from(original.data);
  for(let i=0;i<out.length;i+=4){
   // Keep vanilla shading, zipper/pocket placement, skin pixels and exact alpha.
   if(p.id==='SlasherCoveralls' && original.data[i]>original.data[i+2]*1.13) continue;
   const shade=(original.data[i]+original.data[i+1]+original.data[i+2])/(3*215);
   const fallback=p.id==='SlasherCoveralls'?[32,41,51]:p.id==='HauntedPatientGown'?[170,183,165]:[193,179,157];
   for(let c=0;c<3;c++) out[i+c]=Math.min(255,Math.round((fabric[i+3]>200?fabric[i+c]:fallback[c])*shade));
  }
  await sharp(out,{raw:original.info}).png().toFile(path.join(media,'textures/Clothes/RZHalloween',id+'.png'));
  const guid=crypto.randomUUID();
  let xml=read(path.join(game,'clothing/clothingItems',p.base+'.xml'));
  xml=xml.replace(/<m_GUID>.*?<\/m_GUID>/,`<m_GUID>${guid}</m_GUID>`).replace(/<m_AllowRandomTint>.*?<\/m_AllowRandomTint>/,'<m_AllowRandomTint>false</m_AllowRandomTint>');
  xml=xml.replace(/<(textureChoices|m_BaseTextures)>.*?<\/\1>/,(_,tag)=>`<${tag}>Clothes\\RZHalloween\\${id}</${tag}>`);
  write(path.join(media,'clothing/clothingItems',id+'.xml'),xml);
  guidTable=guidTable.replace('</fileGuidTable>',`\t<files>\n\t\t<path>media/clothing/clothingItems/${id}.xml</path>\n\t\t<guid>${guid}</guid>\n\t</files>\n</fileGuidTable>`);
  const fields={ItemType:'base:clothing',Icon:p.icon,ClothingItem:id,DisplayCategory:'Clothing',BloodLocation:p.blood,BodyLocation:'base:'+p.slot,FabricType:'Cotton',...p.stats,WorldStaticModel:'Base.'+p.model,Tags:p.tags};
  entries+=`\n    item ${id}\n    {\n`+Object.entries(fields).map(([k,v])=>`        ${k} = ${v},`).join('\n')+'\n    }\n';
 }
 write(path.join(media,'fileGuidTable.xml'),guidTable);
 write(itemFile,read(itemFile).replace(/}\s*$/,entries+'\n}\n'));
 for(const lang of ['EN','PT','PTBR']){
  const file=path.join(media,'lua/shared/Translate',lang,'ItemName.json'); const data=JSON.parse(read(file));
  for(const p of pieces) data['RZHalloween.RZHW_'+p.id]=lang==='EN'?p.en:p.pt;
  write(file,JSON.stringify(data,null,4)+'\n');
 }
 const lootFile=path.join(media,'lua/server/Items/RZHW_Distributions.lua');
 const loot=pieces.flatMap(p=>[['CrateCostume',3],['HolidayStuff',2],['BackstageLockers',1]].map(([list,weight])=>`    { "${list}", "RZHalloween.RZHW_${p.id}", ${weight} },`)).join('\n');
 write(lootFile,read(lootFile).replace(/\n}\s*\n\nfor/, '\n'+loot+'\n}\n\nfor'));
 const selectFile=path.join(media,'lua/shared/Definitions/RZHW_ClothingSelection.lua');
 let selection=read(selectFile).replace(/Boilersuit = \{ "RZHalloween.RZHW_SkeletonSuit" \}/g,'Boilersuit = { "RZHalloween.RZHW_SkeletonSuit", "RZHalloween.RZHW_SlasherCoveralls" }');
 selection=selection.replace(/Dress = \{ /g,'TorsoExtra = { "RZHalloween.RZHW_ButcherApron" },\n        Dress = { "RZHalloween.RZHW_HauntedPatientGown", ');
 write(selectFile,selection);
 for(const file of ['mod.info','42/mod.info'])write(path.join(root,file),read(path.join(root,file)).replace('modversion=1.2.0','modversion=1.3.0'));
 console.log('Created 3 vanilla-based Halloween clothes, GUIDs, translations, loot and character selection.');
}
main().catch(e=>{console.error(e);process.exitCode=1});
