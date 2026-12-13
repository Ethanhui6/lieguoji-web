import {Buffer} from 'node:buffer';
// Measure the *presented sheet*, not the bright top of the title screen behind it.
// simctl screenshot returns 8-bit non-interlaced RGB(A) PNGs. No npm install is needed.
import {readFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {inflateSync} from 'node:zlib';

function paeth(left,above,diagonal) {
  const p=left+above-diagonal;
  const a=Math.abs(p-left), b=Math.abs(p-above), c=Math.abs(p-diagonal);
  return a<=b && a<=c ? left : b<=c ? above : diagonal;
}

export function sampleSheet(data, swatches=null) {
  if(data.subarray(0,8).toString('hex')!=='89504e470d0a1a0a' || data.toString('ascii',12,16)!=='IHDR')
    throw Error('设置截图不是 PNG。');
  const width=data.readUInt32BE(16), height=data.readUInt32BE(20), channels=data[25]===6 ? 4 : data[25]===2 ? 3 : 0;
  if(data[24]!==8 || !channels || data[28]!==0 || width<300 || height<=width || width*height>20000000)
    throw Error('需要竖屏且非隔行的 8 位 RGB 或 RGBA 截图。');
  const chunks=[];
  for(let pos=8;pos+12<=data.length;) {
    const n=data.readUInt32BE(pos), tag=data.toString('ascii',pos+4,pos+8);
    if(pos+n+12>data.length) throw Error('不完整的 PNG 块。');
    if(tag==='IDAT') chunks.push(data.subarray(pos+8,pos+8+n));
    if(tag==='IEND') break;
    pos+=n+12;
  }
  const stride=width*channels, size=(stride+1)*height;
  const pixels=inflateSync(Buffer.concat(chunks),{maxOutputLength:size});
  if(pixels.length!==size) throw Error('设置截图总行数不正确。');
  let above=Buffer.alloc(stride), total=0, paper=0, r=0, g=0, b=0;
  for(let y=0;y<Math.floor(height*0.9);y++) {
    const off=(stride+1)*y, kind=pixels[off];
    if(kind>4) throw Error('设置截图编码异常。');
    const row=pixels.subarray(off+1,off+stride+1);
    for(let k=0;kind!==0 && k<stride;k++) {
      const left=k>=channels ? row[k-channels] : 0;
      const up=above[k], corner=k>=channels ? above[k-channels] : 0;
      row[k]+=kind===1 ? left : kind===2 ? up : kind===3 ? ((left+up)>>1) : paeth(left,up,corner);
    }
    above=row;
    if(y<height*0.33 || y%7!==0) continue;
    for(let x=Math.floor(width*0.06);x<width*0.94;x+=7) {
      const k=x*channels;
      if(channels===4 && row[k+3]<230) continue;
      if(swatches) swatches.push(row[k],row[k+1],row[k+2]);
      total++;
      if(Math.min(row[k],row[k+1],row[k+2])<174) continue;
      paper++; r+=row[k]; g+=row[k+1]; b+=row[k+2];
    }
  }
  if(!total) throw Error('设置截图没有可见内容。');
  return {light:paper/total,redMinusBlue:(r-b)/Math.max(1,paper),greenMinusRed:(g-r)/Math.max(1,paper)};
}

// Ignore the changing status bar, map and tab underline. The content
// inside the sheet itself must change after choosing the download action.
export function validateHubContent(first,second) {
  if(first.length<300 || first.length!==second.length) throw Error('行宫两张截图的内容区域无法比较。');
  let delta=0;
  for(let k=0;k<first.length;k+=3) {
    if(Math.max(Math.abs(first[k]-second[k]),Math.abs(first[k+1]-second[k+1]),Math.abs(first[k+2]-second[k+2]))>=28) delta++;
  }
  if(delta * 300 < first.length) throw Error('行宫与版本下载内容重复，未观察到实际切页。');
}
export function checkHubScreenshots(directory) {
  const colors=['palace','download'].map(key=>{
    const rgb=[];
    sampleSheet(readFileSync(join(directory,'01g-'+key+'.png')),rgb);
    return rgb;
  });
  validateHubContent(...colors);
}

export function validateSheets(dark,warm,jade) {
  if(dark.light>0.25) throw Error('烟墨金设置页没有呈现深色面板。');
  if(warm.light<0.60) throw Error('已切换至白纸金线，但设置面板仍为深色。');
  if(jade.light<0.60) throw Error('已切换至青碧舆图，但设置面板仍为深色。');
  if(warm.redMinusBlue<1 || jade.greenMinusRed<1 || warm.redMinusBlue-jade.redMinusBlue<4)
    throw Error('两种浅色面板主色不符，或未能区分。');
}
if(process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  const colors=['settings','vellum','atlas'].map(key=>sampleSheet(readFileSync(join(process.argv[2],'01b-'+key+'.png'))));
  console.log('设置面板取样',JSON.stringify(colors));
  try {validateSheets(...colors);checkHubScreenshots(process.argv[2])} catch(error) {console.error(error.message);process.exitCode=1}
}
