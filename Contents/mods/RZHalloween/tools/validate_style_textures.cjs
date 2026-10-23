const fs=require('fs'),path=require('path');
const sharp=require(process.env.SHARP_PATH||'sharp');
const root=path.resolve(__dirname,'..');
const logoMode=process.argv.includes('--logo');
const records=JSON.parse(fs.readFileSync(path.join(root,'tools/artwork',logoMode?'logo_texture_manifest.json':'style_texture_manifest.json'),'utf8'));
(async()=>{
 for(const record of records){
   const source=await sharp(record.source).resize(512,512,{kernel:'nearest'}).ensureAlpha().raw().toBuffer();
   const {data,info}=await sharp(path.join(root,record.file)).ensureAlpha().raw().toBuffer({resolveWithObject:true});
   if(info.width!==512||info.height!==512)throw Error('Wrong dimensions '+record.id);
   let low=Infinity,high=-Infinity,changed=0;
   for(let i=0;i<data.length;i+=4){
     if(data[i+3]!==source[i+3])throw Error('UV alpha mismatch '+record.id);
     if(data[i+3]>200){
       if(data[i]>25&&data[i+1]>20){const ratio=data[i+1]/data[i];low=Math.min(low,ratio);high=Math.max(high,ratio);}
       if(data[i]!==source[i]||data[i+1]!==source[i+1]||data[i+2]!==source[i+2])changed++;
     }
   }
   if(high-low<.1||changed<200)throw Error('No meaningful original pattern '+record.id);
   console.log('PASS:',record.id,'512px; vanilla alpha exact; multicolour artwork present.');
 }
 const textures=path.join(root,'42/media/textures/Clothes/RZHalloween');
 const prefix=logoMode?'Logo':'';
 if(!fs.readFileSync(path.join(textures,`RZHW_${prefix}TrailCoat.png`)).equals(fs.readFileSync(path.join(textures,`RZHW_${prefix}TrailCoatHoodUp.png`))))throw Error('Hood diffuse mismatch');
})().catch(e=>{console.error(e);process.exitCode=1;});
