// Assemble original ImageGen embroidery into exact vanilla UV layouts.
// SHARP_PATH can point to an installed sharp package. Run: node SCRIPT GAME_MEDIA
const fs=require('fs'), path=require('path');
const sharp=require(process.env.SHARP_PATH || 'sharp');
const root=path.resolve(__dirname,'..'), media=path.join(root,'42/media');
const game=process.argv[2], size=512, scale=size/256;
const logoMode=process.argv.includes('--logo');
const specs=JSON.parse(fs.readFileSync(path.join(root,'tools',logoMode?'logo_collection.json':'style_collection.json'),'utf8'));
const sources=JSON.parse(fs.readFileSync(path.join(root,'tools/artwork/texture_sources.json'),'utf8'));
const outdir=path.join(media,'textures/Clothes/RZHalloween');
const cfg={
 GothicSocks:{style:'gothic',base:[37,24,38],accent:'#792640',decals:[[72,223,24,28],[160,223,24,28]],type:'socks'},
 StreetLegWarmers:{style:'street',base:[66,39,106],accent:'#38bdcd',decals:[[73,220,24,27],[158,220,24,27]],type:'warmers'},
 TrailSocks:{style:'trail',base:[85,94,53],accent:'#cbb88a',decals:[[76,225,18,21],[164,225,18,21]],type:'socks'},
 GothicCoat:{style:'gothic',base:[45,29,43],accent:'#813749',decals:[[107,91,42,49],[13,43,20,23]],type:'coat'},
 StreetJacket:{style:'street',base:[73,42,117],accent:'#31b9c4',decals:[[106,87,44,47],[14,42,21,23]],type:'coat'},
 TrailCoat:{style:'trail',base:[92,100,63],accent:'#cfbc8c',decals:[[72,93,25,28],[167,110,20,22]],type:'coat'},
 GothicBackpack:{style:'gothic',base:[48,31,47],accent:'#8a3650',decals:[[162,35,78,90],[82,140,46,54],[68,194,30,36]],type:'bag'},
 StreetBackpack:{style:'street',base:[55,38,94],accent:'#40c9d2',decals:[[58,66,91,96],[99,130,48,51]],type:'schoolbag'},
 TrailBackpack:{style:'trail',base:[81,93,53],accent:'#c8b281',decals:[[172,45,62,69],[85,143,39,44],[69,198,26,28]],type:'bag'},
};
const svg=(body)=>Buffer.from(`<svg width="512" height="512" viewBox="0 0 256 256" xmlns="http://www.w3.org/2000/svg">${body}</svg>`);
function pattern(c){
 const cream='#d8c9a4', dark='#20202c'; let p='';
 if(c.type==='socks'||c.type==='warmers'){
   const bands=c.style==='gothic'?[214,222,236,246]:c.style==='street'?[207,212,239,246]:[216,221,247];
   for(const y of bands) p+=`<rect x="58" y="${y}" width="144" height="${c.style==='gothic'?5:3}" fill="${c.accent}"/>`;
   if(c.style==='street')for(let y=216;y<251;y+=6)for(let x=65;x<202;x+=6)if((x+y)%12<6)p+=`<rect x="${x}" y="${y}" width="3" height="3" fill="#e9cbdd" opacity=".3"/>`;
   if(c.style==='trail')for(let x=60;x<205;x+=3)p+=`<path d="M${x},212 v42" stroke="${cream}" stroke-width=".45" opacity=".4"/>`;
 } else if(c.type==='coat'){
   for(const x of [0,208]){
     p+=`<rect x="${x}" y="100" width="48" height="17" fill="${c.accent}"/><path d="M${x},103h48 M${x},114h48" stroke="${cream}" stroke-width="1" stroke-dasharray="2 2"/>`;
     p+=`<path d="M${x+8},12 v89 M${x+39},12 v89" stroke="${c.accent}" stroke-width="${c.style==='street'?5:2}"/>`;
   }
   if(c.style==='gothic'){
     p+=`<path d="M62,79 L62,143 L202,143 L202,79" fill="none" stroke="${c.accent}" stroke-width="8"/><path d="M65,83v57h134v-57" fill="none" stroke="${cream}" stroke-width=".7" stroke-dasharray="2 2"/>`;
     for(let y=107;y<144;y+=8)p+=`<path d="M65,${y}l23,15 M65,${y+7}l24,-15" stroke="${c.accent}" opacity=".45"/>`;
   } else if(c.style==='street'){
     p+=`<path d="M53,122L202,89v16L53,138Z" fill="#db448e"/><path d="M53,131L202,98v5L53,136Z" fill="${c.accent}"/>`;
   } else {
     p+=`<path d="M61,126h37v18h-37z M165,126h34v18h-34z" fill="#596342" stroke="${cream}" stroke-width=".7" stroke-dasharray="2 2"/>`;
     for(let y=80;y<148;y+=11)p+=`<path d="M58,${y}q36,-13 68,0t73,0" fill="none" stroke="${cream}" stroke-width=".55" opacity=".3"/>`;
   }
 } else if(c.type==='bag'){
   p+=`<path d="M157,17h86v123h-86z" fill="none" stroke="${c.accent}" stroke-width="7"/><path d="M160,20h80v117h-80z" fill="none" stroke="${cream}" stroke-width="1" stroke-dasharray="2 2"/>`;
   for(const x of [12,109,151])p+=`<path d="M${x},187v62" stroke="${c.accent}" stroke-width="6"/>`;
   p+=`<rect x="51" y="222" width="57" height="18" fill="${c.accent}"/><path d="M55,226h49M55,236h49" stroke="${cream}" stroke-width="1" stroke-dasharray="2 2"/>`;
 } else {
   p+=`<path d="M48,74L158,144l-6,10L42,83Z" fill="#d43c8b"/><path d="M47,81L154,148" stroke="${c.accent}" stroke-width="4"/>`;
   for(const [x,y] of [[44,70],[56,95],[151,104],[57,121]])p+=`<path d="M${x},${y}l8,3 -3,8 -8,-3z" fill="${c.accent}" stroke="${cream}" stroke-width=".7"/>`;
 }
 return p;
}
async function main(){
 fs.mkdirSync(outdir,{recursive:true}); const report=[];
 for(const src of sources){
   const targetId=(logoMode?'Logo':'')+src.id;
   const c=cfg[src.id];
   const input=src.id==='StreetBackpack'?path.join(game,'textures/Clothes/Bag/Schoolbag_Blue.png'):src.source;
   const original=await sharp(input).resize(size,size,{kernel:'nearest'}).ensureAlpha().raw().toBuffer();
   const base=Buffer.from(original), shade=new Float32Array(size*size);
   for(let i=0;i<base.length;i+=4){
     const lum=original[i]*.30+original[i+1]*.59+original[i+2]*.11;
     const divisor=c.type==='bag'?82:c.type==='schoolbag'?90:210;
     const value=Math.max(.25,Math.min(1.35,lum/divisor)); shade[i/4]=value;
     for(let k=0;k<3;k++)base[i+k]=Math.min(255,c.base[k]*value);
   }
   const overlays=[{input:svg(pattern(c)),left:0,top:0}];
   for(const [x,y,w,h] of c.decals){
     let input;
     if(logoMode){
       const width=Math.round(w*scale),height=Math.round(h*scale);
       const backing=await sharp(path.join(root,'tools/artwork/refugio-z-patch-backing.png')).resize(width,height).png().toBuffer();
       let markInput=path.join(root,'tools/artwork/refugio-z-original.png');
       // Small patches use the original red Z, never generated replacement text.
       if(w<32){
         const mark=await sharp(markInput).extract({left:130,top:84,width:65,height:101}).ensureAlpha().raw().toBuffer({resolveWithObject:true});
         // Isolate only the red Z; exclude the adjacent ivory O in the wordmark.
         for(let p=0;p<mark.data.length;p+=4)if(mark.data[p]<mark.data[p+1]*1.6||mark.data[p]<mark.data[p+2]*1.6)mark.data[p+3]=0;
         markInput=await sharp(mark.data,{raw:mark.info}).png().toBuffer();
       }
       const innerW=Math.max(2,Math.floor(width*.82)),innerH=Math.max(2,Math.floor(height*.82));
       const logo=await sharp(markInput).trim().resize(innerW,innerH,{fit:'contain',background:'#0000'}).png().toBuffer();
       input=await sharp(backing).composite([{input:logo,left:Math.floor((width-innerW)/2),top:Math.floor((height-innerH)/2)}]).png().toBuffer();
     }else{
       input=await sharp(path.join(root,'tools/artwork',c.style+'-emblem.png')).trim().resize(Math.round(w*scale),Math.round(h*scale),{fit:'contain',background:'#0000'}).png().toBuffer();
     }
     overlays.push({input,left:Math.round(x*scale),top:Math.round(y*scale)});
   }
   const painted=await sharp(base,{raw:{width:size,height:size,channels:4}}).composite(overlays).raw().toBuffer();
   for(let i=0;i<painted.length;i+=4){
     painted[i+3]=original[i+3]; // all UV islands and alpha remain vanilla-exact
     for(let k=0;k<3;k++)painted[i+k]=Math.round(painted[i+k]*(.75+.25*Math.min(1,shade[i/4])));
   }
   const file=path.join(outdir,'RZHW_'+targetId+'.png');
   await sharp(painted,{raw:{width:size,height:size,channels:4}}).png().toFile(file);
   report.push({id:targetId,file:path.relative(root,file).replaceAll('\\','/'),source:input,width:size,height:size,style:c.style});
 }
 const variantPrefix=logoMode?'Logo':'';
 const same=path.join(outdir,'RZHW_'+variantPrefix+'TrailCoat.png');
 // Both vanilla padded coat XMLs point to this same diffuse map.
 fs.copyFileSync(same,path.join(outdir,'RZHW_'+variantPrefix+'TrailCoatHoodUp.png'));
 const changes=specs.map(s=>({id:s.id,texture:'Clothes\\RZHalloween\\RZHW_'+s.id}));
 for(const s of specs){
   const names=[s.clothingItem]; if(s.isBag)names.push(s.clothingItem+'_RHand',s.clothingItem+'_LHand');
   for(const name of names){
     const file=path.join(media,'clothing/clothingItems',name+'.xml');let xml=fs.readFileSync(file,'utf8');
     xml=xml.replace(/<(textureChoices|m_BaseTextures)>[^<]+<\/\1>/g,(_,tag)=>`<${tag}>Clothes\\RZHalloween\\RZHW_${s.id}</${tag}>`);
     fs.writeFileSync(file,xml);
   }
 }
 const script=path.join(media,'scripts/clothing',logoMode?'logo_collection.txt':'style_collection.txt');
 let text=fs.readFileSync(script,'utf8').replace(/Color(Red|Green|Blue) = \d+/g,'Color$1 = 255');
 fs.writeFileSync(script,text);
 fs.writeFileSync(path.join(root,'tools/artwork',logoMode?'logo_texture_manifest.json':'style_texture_manifest.json'),JSON.stringify(report,null,2));
 console.log('Built 9 '+(logoMode?'Refugio Z logo':'original')+' atlases + hood texture; wired all 16 XMLs.');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
