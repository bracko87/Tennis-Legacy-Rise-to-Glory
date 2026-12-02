'use strict';
function simulateDoubles(input) {
  'use strict';
  const fail = m => { throw new Error(m); };
  if (!input || !Array.isArray(input.teams) || input.teams.length !== 2 ||
      input.teams.some(t => !Array.isArray(t) || t.length !== 2)) fail('Exactly two teams of two required');
  const players = input.teams.flat();
  if (players.some(p => !p || typeof p.id !== 'string' || !p.id.trim()) || new Set(players.map(p => p.id)).size !== 4) fail('Four distinct player IDs required');
  for (const p of players) for (const k of ['serve','return','rally','net']) if (!Number.isFinite(p[k]) || p[k]<0 || p[k]>100) fail('Invalid skill: '+k);
  if (!Number.isInteger(input.seed) || input.seed<0 || input.seed>4294967295) fail('Invalid unsigned seed');
  const cfg = {noAd:true,decidingSet:'matchTiebreak',firstServer:0,decidingReceiver:[0,0],...input.rules};
  if (typeof cfg.noAd!=='boolean'|| !['matchTiebreak','fullSet'].includes(cfg.decidingSet) || !Number.isInteger(cfg.firstServer)||cfg.firstServer<0||cfg.firstServer>3||!Array.isArray(cfg.decidingReceiver)||cfg.decidingReceiver.length!==2||cfg.decidingReceiver.some(x=>x!==0&&x!==1)) fail('Invalid scoring rules');
  const allowed=['noAd','decidingSet','firstServer','decidingReceiver'];
  if (Object.keys(input.rules||{}).some(k=>!allowed.includes(k))) fail('Unknown rule');
  let state=input.seed>>>0;
  function rng(){state=(state+0x6D2B79F5)>>>0;let t=state;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return ((t^(t>>>14))>>>0)/4294967296;}
  const order=[0,2,1,3], team=i=>Math.floor(i/2), mate=i=>i^1;
  let next=cfg.firstServer, sets=[0,0], games=[0,0], points=[0,0], scores=[], events=[];
  const stats=players.map(p=>({playerId:p.id,servicePoints:0,servicePointsWon:0,returnPoints:0,returnPointsWon:0}));
  function point(server,phase,decider=false){
    if(events.length>=20000) fail('Point bound exceeded; no result emitted');
    const side=team(server), other=1-side, parity=(points[0]+points[1])%2;
    const receiver=other*2+(decider?cfg.decidingReceiver[other]:parity);
    const a=players[server],b=players[receiver],c=players[mate(server)],d=players[mate(receiver)];
    const difference=.36*(a.serve-b.return)+.24*(c.net-d.net)+.20*((a.rally+c.rally-b.rally-d.rally)/2)+.20*(a.net-b.net);
    const probability=Math.max(.12,Math.min(.88,.60+difference/180));
    const winner=rng()<probability?side:other;
    points[winner]++;
    stats[server].servicePoints++;stats[receiver].returnPoints++;
    if(winner===side)stats[server].servicePointsWon++;else stats[receiver].returnPointsWon++;
    events.push({index:events.length+1,set:scores.length+1,phase,serverId:a.id,receiverId:b.id,winnerTeam:winner,points:[...points],games:[...games],sets:[...sets]});
    markTransition();
    return winner;
  }
  function markTransition(){
    const event=events[events.length-1];
    event.after={games:[...games],sets:[...sets],completedSets:scores.length};
  }
  function tiebreak(target,phase){
    points=[0,0];const first=next;
    while(true){
      const n=points[0]+points[1],offset=n===0?0:Math.floor((n+1)/2);
      const w=point(order[(first+offset)%4],phase);
      if(points[w]>=target&&points[w]-points[1-w]>=2){next=(first+1)%4;return w;}
    }
  }
  while(Math.max(...sets)<2){
    games=[0,0];points=[0,0];
    if(sets[0]===1&&sets[1]===1&&cfg.decidingSet==='matchTiebreak'){
      const w=tiebreak(10,'matchTiebreak');scores.push({type:'matchTiebreak',score:[...points]});sets[w]++;markTransition();break;
    }
    while(true){
      if(games[0]===6&&games[1]===6){
        const w=tiebreak(7,'setTiebreak');games[w]++;scores.push({type:'set',score:[...games],tiebreak:[...points]});sets[w]++;markTransition();break;
      }
      points=[0,0];const server=order[next];
      while(true){
        const decider=cfg.noAd&&points[0]===3&&points[1]===3;
        const w=point(server,'game',decider);
        if(points[w]>=4&&(decider||points[w]-points[1-w]>=2)){games[w]++;next=(next+1)%4;markTransition();break;}
      }
      const w=games[0]>games[1]?0:1;
      if(games[w]>=6&&games[w]-games[1-w]>=2){scores.push({type:'set',score:[...games]});sets[w]++;markTransition();break;}
    }
  }
  const winnerTeam=sets[0]===2?0:1;
  return {version:'d02-prototype-1',mode:'precalculated',winnerTeam,setsWon:sets,scores,events,stats,teamPoints:[events.filter(e=>e.winnerTeam===0).length,events.filter(e=>e.winnerTeam===1).length]};
}
module.exports={simulateDoubles};
