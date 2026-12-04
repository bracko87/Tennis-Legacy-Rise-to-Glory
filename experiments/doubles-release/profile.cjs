'use strict';
const {simulateDoubles}=require('./engine.cjs');
function profileDoubles(input,simulateDoubles){
  const fail=m=>{throw new Error(m)};
  const finite=(v,min,max,k)=>{if(!Number.isFinite(v)||v<min||v>max)fail('Invalid '+k);return v};
  const clamp=v=>Math.max(0,Math.min(100,v));
  const surfaces=['hard','clay','grass','carpet'];
  if(!input||!surfaces.includes(input.surface)||!Array.isArray(input.teams)||input.teams.length!==2||input.teams.some(t=>!Array.isArray(t)||t.length!==2))fail('Invalid profile fixture');
  const chemistry=input.chemistry??[50,50];
  if(!Array.isArray(chemistry)||chemistry.length!==2)fail('Invalid chemistry');
  chemistry.forEach(v=>finite(v,0,100,'chemistry'));
  const keys=['serve','return_skill','volley','forehand','backhand','movement','stamina','focus','smash','fatigue'];
  const eqKeys=['serve_pct','return_pct','rally_pct','net_pct','movement_pct','stamina_pct','focus_pct'];
  const tactics={
    approach:['Defensive','Balanced','Aggressive'],
    rally:['Shorten points','Balanced rallies','Extend rallies'],
    serve:['Safe first serve','Balanced','Power serving','Serve + 1'],
    returnGame:['Safe return','Balanced','Aggressive return','Attack second serve'],
    courtPosition:['Deep baseline','Normal baseline','Inside baseline','Net attack'],
    target:['Automatic','Backhand','Forehand','Movement','Stamina','Second serve'],
    risk:['Safe','Balanced','Aggressive']
  };
  const effective=input.teams.map((team,side)=>team.map(p=>{
    if(!p||!p.skills||typeof p.id!=='string')fail('Missing player profile');
    const s=p.skills;keys.forEach(k=>finite(s[k],0,100,k));
    const e=p.equipment??{};for(const k of Object.keys(e))if(!eqKeys.includes(k))fail('Unknown equipment modifier '+k);
    const mod=k=>finite(e[k]??0,-50,50,k);
    const t=p.tactic??{};
    if(Object.keys(t).some(k=>!Object.hasOwn(tactics,k)))fail('Unknown tactic field');
    for(const [k,v] of Object.entries(t))if(!tactics[k].includes(v))fail('Invalid tactic '+k);
    const quality=(...values)=>values.reduce((a,b)=>a+b,0)/values.length;
    const delta=(q,scale=.12)=>(q-50)*scale;
    const fatigue=1-.003*s.fatigue;
    const surface=finite(p.surfaceAffinity?.[input.surface]??0,-10,10,'surface affinity');
    const bond=(chemistry[side]-50)*.08;
    let serve=s.serve,ret=s.return_skill,rally=quality(s.forehand,s.backhand,s.movement,s.stamina),net=quality(s.volley,s.smash);
    if(t.serve==='Power serving')serve+=delta(s.serve);
    if(t.serve==='Serve + 1')serve+=delta(quality(s.serve,s.forehand));
    if(t.serve==='Safe first serve')serve+=delta(quality(s.serve,s.focus),.07);
    if(t.returnGame==='Aggressive return')ret+=delta(quality(s.return_skill,s.forehand));
    if(t.returnGame==='Attack second serve')ret+=delta(s.return_skill);
    if(t.returnGame==='Safe return')ret+=delta(quality(s.return_skill,s.focus),.07);
    if(t.rally==='Shorten points')rally+=delta(quality(s.serve,s.forehand,s.volley));
    if(t.rally==='Extend rallies')rally+=delta(quality(s.return_skill,s.movement,s.stamina));
    if(t.courtPosition==='Net attack')net+=delta(quality(s.volley,s.smash,s.serve));
    if(t.courtPosition==='Inside baseline')net+=delta(quality(s.volley,s.movement),.08);
    if(t.courtPosition==='Deep baseline')rally+=delta(quality(s.return_skill,s.movement,s.stamina),.08);
    if(t.approach==='Aggressive')rally+=delta(quality(s.serve,s.forehand,s.volley),.08);
    if(t.approach==='Defensive')rally+=delta(quality(s.return_skill,s.movement,s.stamina),.08);
    if(t.risk==='Aggressive')serve+=delta(quality(s.focus,s.serve,s.forehand),.08);
    if(t.risk==='Safe')ret+=delta(quality(s.focus,s.stamina,s.return_skill),.08);
    // Opponent-specific targeting requires shot-level state; deliberately not used here.
    const apply=(value,pct,bonus=0)=>clamp((value*(1+pct/100)+surface+bonus)*fatigue);
    return {id:p.id,serve:apply(serve,mod('serve_pct')+mod('focus_pct')*.1),return:apply(ret,mod('return_pct')+mod('focus_pct')*.1),rally:apply(rally,mod('rally_pct')+mod('movement_pct')*.25+mod('stamina_pct')*.25,bond),net:apply(net,mod('net_pct')+mod('movement_pct')*.15,bond)};
  }));
  const r=simulateDoubles({teams:effective,seed:input.seed,rules:input.rules});
  return {...r,profileModel:'d02-experimental-1',surface:input.surface};
}
module.exports={profileDoubles,simulateProfileDoubles:input=>profileDoubles(input,simulateDoubles)};
