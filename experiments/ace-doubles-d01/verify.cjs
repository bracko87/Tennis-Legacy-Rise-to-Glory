'use strict';
const {simulateDoubles}=require('./engine.cjs');
function verify(simulateDoubles) {
  const assert=(condition,label)=>{if(!condition)throw new Error(label);};
  const teams=[[{id:'a',serve:60,return:62,rally:61,net:64},{id:'b',serve:58,return:63,rally:60,net:66}],[{id:'c',serve:62,return:60,rally:63,net:61},{id:'d',serve:64,return:58,rally:62,net:59}]];
  let matchTB=0,setTB=0,adv=0,full=0,decidingReceiver=0;
  const ids=['a','b','c','d'], side=id=>ids.indexOf(id)<2?0:1;
  for(let seed=0;seed<500;seed++){
    const rules={noAd:seed%2===0,decidingSet:seed%3===0?'fullSet':'matchTiebreak',firstServer:seed%4,decidingReceiver:[1,1]};
    const input={teams,seed,rules},r=simulateDoubles(input);
    assert(JSON.stringify(r)===JSON.stringify(simulateDoubles(input)),'determinism');
    assert(r.setsWon[r.winnerTeam]===2&&r.scores.length===r.setsWon[0]+r.setsWon[1],'match score');
    const counted=[0,0];
    let last=null;
    for(const e of r.events){
      assert(e.index===(last?.index||0)+1&&side(e.serverId)!==side(e.receiverId),'event identity');
      assert(e.set>=1&&e.set<=r.scores.length,'set index');
      const sameGame=last&&e.set===last.set&&e.phase===last.phase&&String(e.games)===String(last.games);
      const prior=sameGame?last.points:[0,0];
      assert(e.points[e.winnerTeam]===prior[e.winnerTeam]+1&&e.points[1-e.winnerTeam]===prior[1-e.winnerTeam],'point score');
      if(e.phase==='game'&&sameGame)assert(e.serverId===last.serverId,'game server');
      if(e.phase==='game'&&rules.noAd&&prior[0]===3&&prior[1]===3){assert(e.receiverId===ids[(1-side(e.serverId))*2+1],'deciding receiver');decidingReceiver++;}
      if(e.phase==='game'&&!rules.noAd&&Math.max(...e.points)>4)adv++;
      counted[e.winnerTeam]++;last=e;
    }
    assert(String(counted)===String(r.teamPoints),'point count');
    for(const s of r.scores){const hi=Math.max(...s.score),lo=Math.min(...s.score);if(s.type==='matchTiebreak'){assert(hi>=10&&hi-lo===2||hi===10&&hi-lo>=2,'match tiebreak');matchTB++;}else if(s.tiebreak){assert(hi===7&&lo===6&&Math.max(...s.tiebreak)>=7&&Math.abs(s.tiebreak[0]-s.tiebreak[1])>=2,'set tiebreak');setTB++;}else assert((hi===6&&lo<=4)||(hi===7&&lo===5),'normal set');}
    if(r.scores.length===3&&rules.decidingSet==='fullSet')full++;
    assert(r.stats.reduce((n,x)=>n+x.servicePoints,0)===r.events.length&&r.stats.reduce((n,x)=>n+x.returnPoints,0)===r.events.length,'stat reconciliation');
    assert(r.stats.reduce((n,x)=>n+x.servicePointsWon+x.returnPointsWon,0)===r.events.length,'won points reconciliation');
    assert(r.stats.every(x=>x.servicePoints>0&&x.returnPoints>0),'four players participate');
  }
  assert(matchTB&&setTB&&adv&&full&&decidingReceiver,'coverage');
  for(const input of [{teams,seed:-1},{teams:[teams[0],teams[0]],seed:1},{teams,seed:1,rules:{live:true}},{teams,seed:1,rules:{firstServer:4}}]){
    let rejected=false;try{simulateDoubles(input)}catch{rejected=true}assert(rejected,'invalid input rejected');
  }
  return {matches:500,matchTiebreaks:matchTB,setTiebreaks:setTB,extendedAdvantagePoints:adv,fullDecidingSets:full,noAdDecidingPoints:decidingReceiver,negativeCases:4};
}
console.log('D01 prototype checks PASS',verify(simulateDoubles));
