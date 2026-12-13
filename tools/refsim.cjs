// Run the real Matrix Rain Omni motion + rain-camera.js (commit 9b00bc8) in
// node, no WebGL, and dump every drawn glyph copy the way the GPU shader
// places it: "x y size alpha glyph depth". Ground truth for the Lua port.
const fs=require('fs'),vm=require('vm'),path=require('path');
const R=(process.env.MR_REPO||'/home/user/ref/mr')+'/';
const [W,H,steps,phase,seed]=[+process.argv[2]||1600,+process.argv[3]||900,+process.argv[4]||120,process.argv[5]===undefined?1:+process.argv[5],+process.argv[6]||1];
let s=seed;Math.random=()=>{s=(s*16807)%2147483647;return (s-1)/2147483646;};
const html=fs.readFileSync(R+'matrix-rain-utility-suite.html','utf8');
const motion=html.slice(html.indexOf('        const rainMotion ='),html.indexOf('        function drawMatrixRain()'));
const classic=html.match(/^        function drawClassicRain\([^]*?^        \}/m)[0];
const KAT='アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ';
const window={drawCount:10,addEventListener(){},matrixRainTrails:{enabled:false,stepped:true,revision:0,lengthFor:()=>40}};
const ctx=vm.createContext({window,Math,console,
 MatrixRainEngine:{rainConfig:{direction:'down',fontSize:10,primaryColor:'#00ff41',speed:35,density:50,pattern:'classic'}},
 matrixCanvas:{width:W,height:H},matrixCtx:{globalAlpha:1,fillStyle:'#00ff41',fillText(){},save(){},restore(){},clearRect(){}},
 rainCameraGPU:{failed:false,lost:false,invalidate:false},reverseFlowMultiplier:1,
 getNextCharacter:()=>KAT[Math.floor(Math.random()*KAT.length)],performance:{now:()=>0},document:{}});
vm.runInContext(fs.readFileSync(R+'rain-camera-motion.js','utf8'),ctx);
ctx.window.RainCameraMotion=ctx.RainCameraMotion||window.RainCameraMotion;
vm.runInContext(fs.readFileSync(R+'rain-camera.js','utf8').replace('const rainCamera =','var rainCamera =')+'\n'+motion+'\n'+classic+`
var cols=Math.floor(matrixCanvas.width/10),matrixDrops=[];window.dropSpeeds=[];
for(let i=0;i<cols;i++){matrixDrops[i]=(Math.random()*matrixCanvas.height/10)-(Math.random()*50);window.dropSpeeds[i]=0.7+Math.random()*0.6;}
var order=Array.from({length:cols},(_,i)=>i);for(let i=cols-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[order[i],order[j]]=[order[j],order[i]];}
window.activeColumnsMask=new Array(cols).fill(false);const active=Math.max(1,Math.round(cols*50/100));for(let k=0;k<active;k++)window.activeColumnsMask[order[k]]=true;
globalThis.stepOnce=()=>{prepareRainMotion(10);drawClassicRain('x',10,1);rainCamera.advanceFrame();};
globalThis.cam=rainCamera;`,ctx);
for(let i=0;i<steps;i++)ctx.stepOnce();
const cam=ctx.cam;
// MR_CAMERA=corkscrew|gyroscope|showcase and MR_CAMTIME=seconds of camera time
// turn the camera the way rain-camera.js does (angles in degrees).
const camMode=process.env.MR_CAMERA,camTime=+process.env.MR_CAMTIME||0;
if(camMode&&camMode!=='fixed'){const a=ctx.window.RainCameraMotion.angles(camMode,camTime),deg=180/Math.PI;cam.yaw=a.yaw*deg;cam.pitch=a.pitch*deg;cam.roll=a.roll*deg;}
cam.prepareView();const Rm=cam.rotation;
const lev=p=>{const s=Math.floor(p*8);return [1,.68,.45,.29,.18,.105,.06,.032][Math.min(7,s)];};
const age0=cam.frame-1,out=[];
for(const t of cam.tiles){
 for(const m of cam.marks){
  const age=age0-m.frame;if(age>=40)continue;
  let x=m.x,y=m.y,z=m.z;if(age<.5){x-=m.delta[0]*(1-phase);y-=m.delta[1]*(1-phase);z-=m.delta[2]*(1-phase);}
  const wx=x+t.offset[0],wy=y+t.offset[1],wz=z+t.offset[2]-500;
  const vx=Rm[0]*wx+Rm[1]*wy+Rm[2]*wz,vy=Rm[3]*wx+Rm[4]*wy+Rm[5]*wz,vz=Rm[6]*wx+Rm[7]*wy+Rm[8]*wz+500;
  if(vz<=40||vz>=2000)continue;const sc=500/vz;
  const px=W/2+vx*sc,py=H/2+vy*sc,size=10*sc;
  if(px<-2*size||px>W+2*size||py<-2*size||py>H+2*size)continue;
  const sm=(a,b,v)=>{const q=Math.max(0,Math.min(1,(v-a)/(b-a)));return q*q*(3-2*q);};
  const fr=sm(40,80,vz)*(1-sm(1700,2000,vz));const a=lev(age/40)*fr;if(a<=0)continue;
  out.push([px.toFixed(2),py.toFixed(2),size.toFixed(3),a.toFixed(4),KAT.indexOf(m.char)+1,vz.toFixed(1)].join(' '));
 }
}
console.error('marks',cam.marks.length,'tiles',cam.tiles.length,'copies',out.length);
process.stdout.write(out.join('\n')+'\n');
{const b=cam.bounds,r=cam.rotation;let vis=0;const W2=W,H2=H;
for(const tile of cam.tiles){const x=b.center[0]+tile.offset[0],y=b.center[1]+tile.offset[1],z=b.center[2]+tile.offset[2]-500;
const vx=r[0]*x+r[1]*y+r[2]*z,vy=r[3]*x+r[4]*y+r[5]*z,vz=r[6]*x+r[7]*y+r[8]*z+500;const sx=W2/1000,sy=H2/1000;let ok=true;
for(const [a,c,d,e] of [[1,0,sx,0],[-1,0,sx,0],[0,1,sy,0],[0,-1,sy,0],[0,0,1,-40],[0,0,-1,2000]]){const ext=Math.abs(a*r[0]+c*r[3]+d*r[6])*b.half[0]+Math.abs(a*r[1]+c*r[4]+d*r[7])*b.half[1]+Math.abs(a*r[2]+c*r[5]+d*r[8])*b.half[2]+b.pad*(Math.abs(a)+Math.abs(c));if(a*vx+c*vy+d*vz+e+ext<0)ok=false;}
if(ok)vis++;}
console.error('bounds',JSON.stringify(b),'visibleTiles',vis);
const byz={};for(const t of cam.tiles){byz[t.offset[2]]=(byz[t.offset[2]]||0)+1;}console.error('tiles by z',JSON.stringify(byz));}
