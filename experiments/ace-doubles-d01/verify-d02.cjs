'use strict';
const {simulateDoubles}=require('./engine.cjs');
const {simulateProfileDoubles}=require('./profile.cjs');
function verifyD02(sim,run){
  const assert=(v,m)=>{if(!v)throw Error(m)};
  const eq=(a,b,m)=>assert(JSON.stringify(a)===JSON.stringify(b),m);
  const ids=['a','b','c','d'],order=['a','c','b','d'],team=id=>ids.indexOf(id)<2?0:1;
  const players=ids.map(id=>({id,serve:60,return:60,rally:60,net:60}));
  const teams=[players.slice(0,2),players.slice(2)];
  let points=0,transitions=0;
  for(let seed=0;seed<500;seed++){
    const rules={firstServer:seed%4,noAd:seed%2===0,decidingSet:seed%3?'matchTiebreak':'fullSet',decidingReceiver:[0,1]};
    const r=sim({teams,seed,rules});let cursor=rules.firstServer,sets=[0,0],games=[0,0],p=[0,0],finished=[],terminal=false;
    for(const e of r.events){
      assert(!terminal,'point after match');points++;
      eq(e.set,finished.length+1,'set number');eq(e.games,games,'pre games');eq(e.sets,sets,'pre sets');
      const phase=sets[0]===1&&sets[1]===1&&rules.decidingSet==='matchTiebreak'?'matchTiebreak':games[0]===6&&games[1]===6?'setTiebreak':'game';
      eq(e.phase,phase,'phase');
      const n=p[0]+p[1],offset=phase==='game'?0:n===0?0:Math.floor((n+1)/2);
      const server=order[(cursor+offset)%4];eq(e.serverId,server,'service rotation');
      const other=1-team(server),dec=phase==='game'&&rules.noAd&&p[0]===3&&p[1]===3;
      eq(e.receiverId,ids[other*2+(dec?rules.decidingReceiver[other]:n%2)],'return rotation');
      const w=e.winnerTeam;assert(w===0||w===1,'winner');p[w]++;eq(e.points,p,'point score');
      const end=phase==='game'?p[w]>=4&&(dec||p[w]-p[1-w]>=2):p[w]>=(phase==='matchTiebreak'?10:7)&&p[w]-p[1-w]>=2;
      if(end){
        transitions++;cursor=(cursor+1)%4;
        if(phase==='matchTiebreak'){sets[w]++;finished.push({type:'matchTiebreak',score:[...p]});}
        else {games[w]++;if(phase==='setTiebreak'){sets[w]++;finished.push({type:'set',score:[...games],tiebreak:[...p]});}
        else if(games[w]>=6&&games[w]-games[1-w]>=2){sets[w]++;finished.push({type:'set',score:[...games]});}}
      }
      eq(e.after,{games:[...games],sets:[...sets],completedSets:finished.length},'post-point state');
      if(end){p=[0,0];if(e.after.completedSets===e.set){games=[0,0];terminal=sets[w]===2;}}
    }
    assert(terminal,'incomplete match');eq(finished,r.scores,'scores');eq(sets,r.setsWon,'sets');eq(r.winnerTeam,sets[0]===2?0:1,'winner');
  }
  const skills={serve:65,return_skill:65,volley:65,forehand:65,backhand:65,movement:65,stamina:65,focus:65,smash:65,fatigue:0};
  const base={teams:teams.map(t=>t.map(p=>({id:p.id,skills:{...skills}}))),surface:'hard',seed:42};
  const clone=()=>JSON.parse(JSON.stringify(base));
  const wins=input=>{let n=0;for(let seed=0;seed<350;seed++)n+=run({...input,seed}).winnerTeam===0?1:0;return n};
  const baseline=wins(base),fatigued=clone(),equipped=clone(),surface=clone(),chem=clone(),tactic=clone();
  fatigued.teams[0].forEach(p=>p.skills.fatigue=100);
  equipped.teams[0].forEach(p=>p.equipment={serve_pct:20,return_pct:20,net_pct:20,rally_pct:20});
  surface.teams[0].forEach(p=>p.surfaceAffinity={hard:10,clay:-10});
  chem.chemistry=[100,0];
  tactic.teams[0].forEach(p=>p.tactic={serve:'Power serving',returnGame:'Aggressive return',courtPosition:'Net attack',rally:'Shorten points',approach:'Aggressive',risk:'Aggressive'});
  const effects={baseline,fatigued:wins(fatigued),equipped:wins(equipped),surface:wins(surface),chemistry:wins(chem),tactics:wins(tactic)};
  assert(effects.fatigued<baseline&&effects.equipped>baseline&&effects.surface>baseline&&effects.chemistry>baseline&&effects.tactics>baseline,'directional effects');
  eq(run(base),run(base),'profile determinism');
  let negative=0;for(const mutate of [x=>x.surface='ice',x=>x.chemistry=[101,50],x=>x.teams[0][0].skills.fatigue=-1,x=>x.teams[0][0].equipment={serve_pct:51},x=>x.teams[0][0].tactic={serve:'live'},x=>x.teams[0][0].tactic={live:true}]){const x=clone();mutate(x);try{run(x)}catch{negative++;}}
  eq(negative,6,'negative tests');
  return {independentReplayMatches:500,points,transitions,profileMatches:2100,effects,negative};
}
console.log('D02 checks PASS',verifyD02(simulateDoubles,simulateProfileDoubles));
