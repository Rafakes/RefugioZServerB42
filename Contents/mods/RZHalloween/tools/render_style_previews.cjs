// CPU UV preview using the real vanilla .x geometry and final mod PNGs.
const fs=require('fs'),path=require('path');
const sharp=require(process.env.SHARP_PATH||'sharp');
const root=path.resolve(__dirname,'..'),media=path.join(root,'42/media'),game=process.argv[2];
const logoMode=process.argv.includes('--logo');
const specs=JSON.parse(fs.readFileSync(path.join(root,'tools',logoMode?'logo_collection.json':'style_collection.json'),'utf8')).filter(s=>!(s.sourceId||s.id).endsWith('HoodUp'));
function mesh(file){
 const text=fs.readFileSync(file,'utf8');
 const start=/\n\s*Mesh\s+(?:[\w.]+\s*)?\{/.exec(text);if(!start)throw Error('No mesh: '+file);
 let pos=start.index+start[0].length;
 function num(){const match=/[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?/g;match.lastIndex=pos;const m=match.exec(text);if(!m)throw Error('No number');pos=match.lastIndex;return +m[0];}
 const n=num(),points=[];for(let i=0;i<n;i++)points.push([num(),num(),num()]);
 const count=num(),faces=[];for(let i=0;i<count;i++){const len=num(),p=[];for(let j=0;j<len;j++)p.push(num());for(let j=1;j<len-1;j++)faces.push([p[0],p[j],p[j+1]]);}
 const uvstart=text.indexOf('MeshTextureCoords',pos);let uvcount,uvs=[];
 if(uvstart>=0){
   pos=text.indexOf('{',uvstart)+1;uvcount=num();for(let i=0;i<uvcount;i++)uvs.push([num(),num()]);
 } else {
   const decl=text.indexOf('DeclData',pos);if(decl<0)throw Error('Missing UVs');pos=text.indexOf('{',decl)+1;
   const entries=num();let stride=0,offset=-1;
   for(let i=0;i<entries;i++){const type=num(),method=num(),usage=num(),index=num();if(usage===5&&index===0)offset=stride;stride+=({0:1,1:2,2:3,3:4})[type];}
   const count=num(),raw=[];for(let i=0;i<count;i++)raw.push(num());
   if(offset<0||raw.length!==n*stride)throw Error('Invalid DeclData');
   const word=Buffer.alloc(4),asFloat=v=>{word.writeUInt32LE(v>>>0);return word.readFloatLE();};
   uvcount=n;for(let i=0;i<n;i++)uvs.push([asFloat(raw[i*stride+offset]),asFloat(raw[i*stride+offset+1])]);
 }
 if(uvcount!==n)throw Error('UV count'); return {points,faces,uvs};
}
function resolve(name){
 let relative=name.replaceAll('\\','/').replace(/^media\/models_X\//i,'').replace(/\.(x|fbx)$/i,'');
 const file=path.join(game,'models_X',relative+'.x');if(!fs.existsSync(file))throw Error(file);return file;
}
function render(mesh,texture,angle,W=256,H=320,closeup=false,debug=false){
 const {data,info}=texture,tw=info.width,th=info.height;
 const sample=(u,v)=>{const x=Math.max(0,Math.min(tw-1,Math.floor(u*tw))),y=Math.max(0,Math.min(th-1,Math.floor(v*th)));return (y*tw+x)*4;};
 const active=mesh.faces.filter(f=>{const uv=f.map(i=>mesh.uvs[i]);return [...uv,[(uv[0][0]+uv[1][0]+uv[2][0])/3,(uv[0][1]+uv[1][1]+uv[2][1])/3]].some(p=>data[sample(...p)+3]>50);});
 const c=Math.cos(angle),s=Math.sin(angle);
 const pts=mesh.points.map(p=>[c*p[0]+s*p[2],p[1],-s*p[0]+c*p[2]]);
 const used=active.flat().map(i=>pts[i]);
 const min=[0,1,2].map(k=>Math.min(...used.map(p=>p[k]))),max=[0,1,2].map(k=>Math.max(...used.map(p=>p[k])));
 const factor=closeup ? (H-28)/(max[1]-min[1]) : Math.min((W-28)/(max[0]-min[0]),(H-28)/(max[1]-min[1]));
 const screen=pts.map(p=>[(p[0]-(min[0]+max[0])/2)*factor+W/2,H/2-(p[1]-(min[1]+max[1])/2)*factor,p[2]]);
 const output=Buffer.alloc(W*H*4),depth=new Float32Array(W*H).fill(-Infinity),debugUV=new Float32Array(W*H*2);
 for(const f of active){
   const [a,b,c]=f.map(i=>screen[i]),uv=f.map(i=>mesh.uvs[i]);
   const den=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1]);if(Math.abs(den)<.001)continue;
   const x0=Math.max(0,Math.floor(Math.min(a[0],b[0],c[0]))),x1=Math.min(W-1,Math.ceil(Math.max(a[0],b[0],c[0])));
   const y0=Math.max(0,Math.floor(Math.min(a[1],b[1],c[1]))),y1=Math.min(H-1,Math.ceil(Math.max(a[1],b[1],c[1])));
   const p=f.map(i=>pts[i]),u=p[1].map((v,i)=>v-p[0][i]),v=p[2].map((q,i)=>q-p[0][i]);
   const normal=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]],len=Math.hypot(...normal)||1;
   const light=.78+.22*Math.abs((normal[1]*.55+normal[2]*.83)/len);
   for(let y=y0;y<=y1;y++)for(let x=x0;x<=x1;x++){
     const w0=((b[1]-c[1])*(x-c[0])+(c[0]-b[0])*(y-c[1]))/den;
     const w1=((c[1]-a[1])*(x-c[0])+(a[0]-c[0])*(y-c[1]))/den,w2=1-w0-w1;
     if(w0<0||w1<0||w2<0)continue;const z=w0*a[2]+w1*b[2]+w2*c[2],at=y*W+x;if(z<=depth[at])continue;
     const t=sample(w0*uv[0][0]+w1*uv[1][0]+w2*uv[2][0],w0*uv[0][1]+w1*uv[1][1]+w2*uv[2][1]);
     if(data[t+3]<50)continue;
     debugUV[at*2]=w0*uv[0][0]+w1*uv[1][0]+w2*uv[2][0];debugUV[at*2+1]=w0*uv[0][1]+w1*uv[1][1]+w2*uv[2][1];
     depth[at]=z; for(let k=0;k<3;k++)output[at*4+k]=Math.round(data[t+k]*light);output[at*4+3]=data[t+3];
   }
 }
 if(debug)console.log('UV front samples', [.3,.45,.6,.75].map(y=>{const at=Math.floor(y*H)*W+Math.floor(W/2);return [y,Math.round(debugUV[at*2]*256),Math.round(debugUV[at*2+1]*256)];}));
 // PZ imports these .x meshes as left-handed. Its camera-right is opposite this
 // simple right-handed rasterizer's x axis; correct the preview, not the logo PNG.
 return sharp(output,{raw:{width:W,height:H,channels:4}}).flop().png().toBuffer();
}
async function main(){
 const layers=[],w=1280,h=1298,cw=420,ch=390;
 layers.push({input:Buffer.from(`<svg width="${w}" height="110"><text x="24" y="36" font-size="26" fill="#f4eadb" font-family="Arial">${logoMode?'REFUGIO Z — COLECAO COM LOGO':'RZ — NOVAS TEXTURAS'}</text><text x="24" y="67" font-size="16" fill="#b4bac9" font-family="Arial">Previa tecnica: PNGs finais aplicados aos modelos vanilla, fora do jogo</text><text x="24" y="94" font-size="14" fill="#a0a7b8" font-family="Arial">${logoMode?'Logo original preservado; emblema Z nas pecas pequenas':'GOTICO / MARIPOSA - URBANO / ESTRELA - TRILHA / MONTANHA'}</text></svg>`),left:0,top:0});
 for(let i=0;i<specs.length;i++){
   const s=specs[i],xml=fs.readFileSync(path.join(media,'clothing/clothingItems',s.clothingItem+'.xml'),'utf8');
   const model=xml.match(/<m_MaleModel>([^<]*)/)[1]||'skinned/MaleBody';
   const m=mesh(resolve(model));const texture=await sharp(path.join(media,'textures/Clothes/RZHalloween',s.clothingItem+'.png')).ensureAlpha().raw().toBuffer({resolveWithObject:true});
   const x=(i%3)*cw+10,y=Math.floor(i/3)*ch+115;
   const coat=s.id.endsWith('Coat')||s.id.endsWith('StreetJacket');
   const front=await render(m,texture,.28,198,300,coat,s.id==='GothicBackpack'),back=await render(m,texture,Math.PI+.28,198,300,coat);
   layers.push({input:front,left:x+5,top:y+35},{input:back,left:x+205,top:y+35});
   layers.push({input:Buffer.from(`<svg width="410" height="50"><rect width="410" height="34" rx="5" fill="#262b36"/><text x="10" y="23" font-size="16" fill="#f4eadb" font-family="Arial">${s.pt.replace(' - Refugio Z','').replaceAll('&','&amp;')}</text></svg>`),left:x,top:y});
   // Inventory icon is rendered from the real mesh with the new diffuse texture.
   const icon=await sharp(front).trim().resize(64,64,{fit:'contain',background:'#0000'}).png().toBuffer();
   await sharp(icon).toFile(path.join(media,'textures','Item_'+s.clothingItem+'.png'));
   console.log(s.id,m.points.length,'vertices',m.faces.length,'triangles');
 }
 await sharp({create:{width:w,height:h,channels:4,background:'#151923'}}).composite(layers).png().toFile(path.join(root,'tools/artwork',logoMode?'logo-model-preview.png':'style-model-preview.png'));
 const prefix=logoMode?'Logo':'';
 fs.copyFileSync(path.join(media,`textures/Item_RZHW_${prefix}TrailCoat.png`),path.join(media,`textures/Item_RZHW_${prefix}TrailCoatHoodUp.png`));
 const file=path.join(media,'scripts/clothing',logoMode?'logo_collection.txt':'style_collection.txt');let script=fs.readFileSync(file,'utf8');
 script=script.replace(/(item (RZHW_\w+)\s*\{)([^}]+)/g,(_,head,id,body)=>head+body.replace(/Icon = [^,]+,/,`Icon = ${id},`));fs.writeFileSync(file,script);
}
main().catch(e=>{console.error(e);process.exitCode=1;});
