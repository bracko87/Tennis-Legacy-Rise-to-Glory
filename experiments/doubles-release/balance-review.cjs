'use strict';
// Experimental calibration only. Do not select this model in the worker without approval.
const {profileDoubles}=require('./profile.cjs');
const {simulateDoubles}=require('./engine.cjs');
const MODEL='d02-balance-review-2';
const surfaceAdjustments=Object.freeze({
 hard:{serve:0,return:0,rally:0,net:0},
 clay:{serve:-2,return:1,rally:2,net:-1},
 grass:{serve:2,return:-1,rally:-1,net:1},
 carpet:{serve:1,return:-0.5,rally:0,net:0.5}
});
const strengthScale=.72,fatigueScale=2/3;
const clamp=v=>Math.max(0,Math.min(100,v));
function simulateBalancedDoubles(input){
 // Validate the original inputs before scaling anything. The injected engine
 // sees only the effective four-player strengths from the existing profile.
 const r=profileDoubles(input,({teams,seed,rules})=>{
  const adjustment=surfaceAdjustments[input.surface];
  const effective=teams.map(t=>t.map(p=>({id:p.id,...Object.fromEntries(['serve','return','rally','net'].map(k=>[k,clamp(50+(p[k]-50)*strengthScale+adjustment[k])]))})));
  return simulateDoubles({teams:effective,seed,rules});
 });
 return {...r,profileModel:MODEL};
}
function simulateModeratedDoubles(input){
 // A separate fatigue alternative, with explicit original range checks.
 if(!input?.teams||!Array.isArray(input.teams)||input.teams.some(t=>!Array.isArray(t)||t.some(p=>!Number.isFinite(p?.skills?.fatigue)||p.skills.fatigue<0||p.skills.fatigue>100)))throw Error('Invalid fatigue');
 return {...simulateBalancedDoubles({...input,teams:input.teams.map(t=>t.map(p=>({...p,skills:{...p.skills,fatigue:p.skills.fatigue*fatigueScale}})) )}),profileModel:'d02-balance-review-2-moderated'};
}
module.exports={MODEL,simulateBalancedDoubles,simulateModeratedDoubles};
