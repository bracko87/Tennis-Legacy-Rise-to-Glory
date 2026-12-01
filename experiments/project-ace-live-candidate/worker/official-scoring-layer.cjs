'use strict';
// Explicit, review-only projection of archived equipment/staff layer onto Ace ratings.
// This is not a port of Legacy's point probability model or base ratings.
const V='ace-official-career-review-0.8.2';
const keys=['serve','return','rally','net'];
const missingKeys=['racket','shoes','apparel'];
const range=(v,lo,hi,k)=>{if(typeof v!=='number'||!Number.isFinite(v)||v<lo||v>hi)throw Error('Invalid official '+k);return v;};
// Round decimal ties away from zero (all supported ratings are non-negative).
const round2=x=>Math.round((x+Number.EPSILON*Math.max(1,Math.abs(x))*4)*100)/100;
function validate(x){
 if(!x||Object.keys(x).sort().join(',')!=='equipment,missing,sourceBridgeSha256,staffMultiplier'||!x.equipment||!x.missing||!/^([a-f0-9]{64})$/.test(x.sourceBridgeSha256))throw Error('Invalid official scoring contract');
 if(Object.keys(x.equipment).sort().join(',')!=='net,rally,return,serve'||Object.keys(x.missing).sort().join(',')!=='apparel,racket,shoes')throw Error('Invalid official scoring keys');
 const equipment=Object.fromEntries(keys.map(k=>[k,range(x.equipment[k],-4,4,k)]));
 const missing=Object.fromEntries(missingKeys.map(k=>{if(typeof x.missing[k]!=='boolean')throw Error('Invalid missing '+k);return [k,x.missing[k]];}));
 return {equipment,missing,staffMultiplier:range(x.staffMultiplier,1,1.02,'staff multiplier'),sourceBridgeSha256:x.sourceBridgeSha256};
}
function penalty(m,k){return (m.racket?.65:1)*(m.shoes?(k==='serve'?1:k==='effective_overall'?.95:.93):1)*(m.apparel?.97:1);}
// Do not round a neutral layer: preserve accepted Ace probabilities bit-for-bit.
function applyRating(v,k,x){range(v,0,100,'base rating');if(!keys.includes(k)&&k!=='effective_overall')throw Error('Invalid rating kind');
 const e=k==='effective_overall'?keys.reduce((a,k)=>a+x.equipment[k],0)/4:x.equipment[k];
 const a=e===0?v:round2(v*(1+e/100));
 const b=x.staffMultiplier===1?a:round2(a*x.staffMultiplier);
 const factor=penalty(x.missing,k);return factor===1?b:round2(b*factor);
}
function applyEffective(base,layer){const x=validate(layer);return {...base,serve:Math.min(100,applyRating(base.serve,'serve',x)),ret:Math.min(100,applyRating(base.ret,'return',x)),rally:Math.min(100,applyRating(base.rally,'rally',x))};}
module.exports={V,validate,penalty,applyRating,applyEffective};
