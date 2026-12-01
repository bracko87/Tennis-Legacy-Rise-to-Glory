'use strict';
// Pure projection of the archived core rating factors. Inputs are resolved official values,
// NOT a weather generator, injury resolver or verified production snapshot. No integration into 0.8.1.
const number=(v,k)=>{if(typeof v!=='number'||!Number.isFinite(v))throw Error('Invalid '+k);return v;};
const range=(v,lo,hi,k)=>{number(v,k);if(v<lo||v>hi)throw Error('Out of bounds '+k);return v;};
const ratings=['serve','return','rally','net'];
const skills=['serve','return_skill','movement','backhand','forehand','stamina','volley','smash'];
function weatherFactors(w,p){
 if(!w||!['outdoor','indoor'].includes(w.environment)||!['none','light_drizzle'].includes(w.precipitation))throw Error('Unsupported weather');
 const fatigue=range(p.fatigue,0,100,'fatigue'),stamina=range(p.stamina,0,100,'stamina'),focus=range(p.focus,0,100,'focus');
 // Deliberately conservative review input domain. The archive generator's bounds are not yet verified.
 const heat=range(w.heat_index,0,1,'heat index'),wind=range(w.wind_index,0,1,'wind index');
 if(w.environment==='indoor')return {serve:1,return:1,rally:1,net:1,ueDelta:0,heatPenalty:0,windPenalty:0};
 const hp=heat*(fatigue/100)**1.45*Math.max(.55,1-(stamina-50)/160),wp=wind*Math.max(.55,1-(focus-50)/120);
 const drizzle=w.precipitation==='light_drizzle';
 return {serve:(1-hp*.035)*(1-wp*.025),return:(1-hp*.045)*(1-wp*.018),rally:(1-hp*.055)*(1-wp*.020)*(drizzle?.996:1),net:(1-hp*.030)*(drizzle?.997:1),ueDelta:wp*.018+(drizzle?.003:0),heatPenalty:hp,windPenalty:wp};
}
function injuryFactors(injury){
 if(!injury||!injury.skill_modifiers||typeof injury.skill_modifiers!=='object'||Array.isArray(injury.skill_modifiers))throw Error('Invalid injury contract');
 const raw=injury.skill_modifiers;for(const k of Object.keys(raw))if(!skills.includes(k))throw Error('Unmapped injury skill '+k);
 const m=Object.fromEntries(skills.map(k=>[k,range(raw[k]??0,-1,0,k)]));
 const out={serve:1+m.serve+.35*m.movement,return:1+m.return_skill+.55*m.movement+.15*m.backhand+.15*m.forehand,rally:1+.30*m.forehand+.30*m.backhand+.25*m.movement+.15*m.stamina,net:1+.45*m.volley+.30*m.smash+.25*m.movement};
 for(const k of ratings)range(out[k],0,1,'combined injury '+k);return out;
}
function apply(base,condition,weather,injury){
 const w=weatherFactors(weather,condition),i=injuryFactors(injury);const out={};
 for(const k of ratings)out[k]=range(base[k],0,100,k)*w[k]*i[k];
 return {ratings:out,ueDelta:w.ueDelta,heatPenalty:w.heatPenalty,windPenalty:w.windPenalty};
}
module.exports={weatherFactors,injuryFactors,apply};
