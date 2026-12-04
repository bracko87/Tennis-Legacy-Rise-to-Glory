'use strict';
const {simulateDoubles}=require('./engine.cjs');
function verifyD03(sim){
  const assert=(v,m)=>{if(!v)throw Error(m)};
  const players=['a','b','c','d'].map((id,i)=>({id,serve:45+i*12,return:70-i*8,rally:50+i*9,net:40+i*15}));
  const teams=[players.slice(0,2),players.slice(2)],ids=players.map(p=>p.id),side=id=>Math.floor(ids.indexOf(id)/2);
  const totals={matches:0,points:0,aces:0,doubleFaults:0,rallyWinners:0,forcedErrors:0,unforcedErrors:0,netPoints:0,breakPoints:0,breaks:0,serviceGames:0};
  for(let seed=0;seed<600;seed++){
    const rules={noAd:seed%2===0,decidingSet:seed%3?'matchTiebreak':'fullSet',firstServer:seed%4};
    const r=sim({teams,seed,rules});totals.matches++;totals.points+=r.events.length;
    const independently=ids.map(playerId=>({playerId,servicePoints:0,servicePointsWon:0,returnPoints:0,returnPointsWon:0,firstServesIn:0,firstServePointsWon:0,secondServePoints:0,secondServePointsWon:0,aces:0,doubleFaults:0,winners:0,rallyWinners:0,forcedErrors:0,unforcedErrors:0,netPoints:0,netPointsWon:0,breakPointsFaced:0,breakPointsSaved:0,breakPointsOpportunities:0,breakPointsConverted:0,serviceGames:0,serviceGamesHeld:0}));
    const index=id=>independently[ids.indexOf(id)];
    const games=[0,0],breaks=[0,0],won=[0,0];
    for(const e of r.events){
      const s=index(e.serverId),ret=index(e.receiverId),actor=index(e.actorId),st=side(e.serverId),w=e.winnerTeam,rt=1-st;
      assert(s&&ret&&actor&&side(e.receiverId)===rt,'participant');
      assert(e.serveNumber===(e.firstIn?1:2),'serve number');
      assert(['ace','doubleFault','winner','forcedError','unforcedError'].includes(e.outcome),'outcome enum');
      if(e.outcome==='ace'||e.outcome==='doubleFault'){
        assert(e.actorId===e.serverId&&e.netPlayers.length===0,'serve-ending actor/net');
        assert(e.outcome==='ace'?w===st:w===rt&&!e.firstIn,'serve-ending winner');
      }else assert(side(e.actorId)===(e.outcome==='winner'?w:1-w),'rally actor side');
      assert(new Set(e.netPlayers).size===e.netPlayers.length&&e.netPlayers.every(id=>ids.includes(id))&&new Set(e.netPlayers.map(side)).size===e.netPlayers.length,'net players');
      s.servicePoints++;ret.returnPoints++;won[w]++;
      if(w===st)s.servicePointsWon++;else ret.returnPointsWon++;
      if(e.firstIn){s.firstServesIn++;if(w===st)s.firstServePointsWon++;}else{s.secondServePoints++;if(w===st)s.secondServePointsWon++;}
      if(e.outcome==='ace'){actor.aces++;actor.winners++;totals.aces++;}
      if(e.outcome==='doubleFault'){actor.doubleFaults++;totals.doubleFaults++;}
      if(e.outcome==='winner'){actor.rallyWinners++;actor.winners++;totals.rallyWinners++;}
      if(e.outcome==='forcedError'){actor.forcedErrors++;totals.forcedErrors++;}
      if(e.outcome==='unforcedError'){actor.unforcedErrors++;totals.unforcedErrors++;}
      for(const id of e.netPlayers){index(id).netPoints++;totals.netPoints++;if(side(id)===w)index(id).netPointsWon++;}
      const before=e.points.map((n,i)=>n-(i===w?1:0));
      const bp=e.phase==='game'&&((rules.noAd&&before[0]===3&&before[1]===3)||(before[rt]>=3&&before[rt]>before[st]));
      assert(bp===e.breakPoint,'break point flag');
      if(bp){s.breakPointsFaced++;ret.breakPointsOpportunities++;totals.breakPoints++;if(w===st)s.breakPointsSaved++;else{ret.breakPointsConverted++;totals.breaks++;}}
      if(e.phase==='game'&&e.after.games[w]>e.games[w]){
        games[st]++;s.serviceGames++;totals.serviceGames++;
        if(w===st)s.serviceGamesHeld++;else breaks[w]++;
      }
    }
    for(const p of independently)for(const [k,v] of Object.entries(p))assert(r.stats.find(x=>x.playerId===p.playerId)[k]===v,'individual '+k);
    for(let i=0;i<2;i++){
      const t=r.teamStats[i],ps=independently.slice(i*2,i*2+2);
      for(const k of Object.keys(ps[0]).filter(k=>k!=='playerId'))assert(t[k]===ps[0][k]+ps[1][k],'team '+k);
      assert(t.pointsWon===won[i]&&t.returnGames===games[1-i]&&t.returnGamesWon===breaks[i],'team games');
      assert(t.servicePoints===t.firstServesIn+t.secondServePoints&&t.servicePointsWon===t.firstServePointsWon+t.secondServePointsWon,'serve identity');
      assert(t.breakPointsSaved+t.breakPointsConverted!==undefined,'counts');
      assert(t.breakPointsConverted===t.returnGamesWon,'break conversion');
      assert(t.breakPointsFaced===t.breakPointsSaved+r.teamStats[1-i].breakPointsConverted,'break balance');
      assert(t.winners===t.aces+t.rallyWinners,'winner identity');
      assert(t.netPointsWon<=t.netPoints,'net bounds');
    }
    assert(r.teamStats.reduce((n,t)=>n+t.aces+t.doubleFaults+t.rallyWinners+t.forcedErrors+t.unforcedErrors,0)===r.events.length,'outcome partition');
    assert(JSON.stringify(r)===JSON.stringify(sim({teams,seed,rules})),'determinism');
  }
  for(const k of Object.keys(totals))assert(totals[k]>0,'coverage '+k);
  return totals;
}
console.log('D03 checks PASS',verifyD03(simulateDoubles));
