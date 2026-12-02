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
  function point(server,phase,decider=false){
    if(events.length>=20000) fail('Point bound exceeded; no result emitted');
    const side=team(server), other=1-side, parity=(points[0]+points[1])%2;
    const receiver=other*2+(decider?cfg.decidingReceiver[other]:parity);
    const a=players[server],b=players[receiver],c=players[mate(server)],d=players[mate(receiver)];
    const difference=.36*(a.serve-b.return)+.24*(c.net-d.net)+.20*((a.rally+c.rally-b.rally-d.rally)/2)+.20*(a.net-b.net);
    const probability=Math.max(.12,Math.min(.88,.60+difference/180));
    const breakPoint=phase==='game'&&(decider||(points[other]+1>=4&&points[other]+1-points[side]>=2));
    const detail=playPoint(players,server,receiver,probability,rng);
    const winner=detail.winnerTeam;
    points[winner]++;
    events.push({index:events.length+1,set:scores.length+1,phase,serverId:a.id,receiverId:b.id,...detail,breakPoint,points:[...points],games:[...games],sets:[...sets]});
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
  const statistics=aggregateStatistics(input.teams,events);
  return {version:'d03-prototype-1',mode:'precalculated',winnerTeam,setsWon:sets,scores,events,stats:statistics.players,teamStats:statistics.teams,teamPoints:statistics.teams.map(t=>t.pointsWon)};
}
function playPoint(players,server,receiver,probability,rng){
  const side=Math.floor(server/2),other=1-side,a=players[server],b=players[receiver];
  const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
  const firstIn=rng()<clamp(.60+(a.serve-50)*.002,.45,.78);
  const serveNumber=firstIn?1:2;
  const secondFault=!firstIn&&rng()<clamp(.10-(a.serve-50)*.0012,.025,.18);
  if(secondFault)return {winnerTeam:other,firstIn,serveNumber,outcome:'doubleFault',actorId:a.id,netPlayers:[]};
  const aceChance=clamp((firstIn?.075:.015)+(a.serve-b.return)*.0012,.005,.20);
  if(rng()<aceChance)return {winnerTeam:side,firstIn,serveNumber,outcome:'ace',actorId:a.id,netPlayers:[]};
  const winnerTeam=rng()<clamp(probability+(firstIn?.015:-.065),.08,.92)?side:other;
  const net=[];
  for(const t of [0,1]){
    const i=t*2,j=i+1;
    const candidate=rng()<.5?i:j;
    if(rng()<clamp(.30+players[candidate].net*.003,.25,.65))net.push(candidate);
  }
  const outcomeRoll=rng();
  const outcome=outcomeRoll<.39?'winner':outcomeRoll<.72?'forcedError':'unforcedError';
  const actorTeam=outcome==='winner'?winnerTeam:1-winnerTeam;
  const atNet=net.find(i=>Math.floor(i/2)===actorTeam);
  const actor=atNet!==undefined&&rng()<.66?atNet:actorTeam*2+(rng()<.5?0:1);
  return {winnerTeam,firstIn,serveNumber,outcome,actorId:players[actor].id,netPlayers:net.map(i=>players[i].id)};
}
function aggregateStatistics(teams,events){
  const ids=teams.flat().map(p=>p.id),side=id=>Math.floor(ids.indexOf(id)/2);
  const fields=['servicePoints','servicePointsWon','returnPoints','returnPointsWon','firstServesIn','firstServePointsWon','secondServePoints','secondServePointsWon','aces','doubleFaults','winners','rallyWinners','forcedErrors','unforcedErrors','netPoints','netPointsWon','breakPointsFaced','breakPointsSaved','breakPointsOpportunities','breakPointsConverted','serviceGames','serviceGamesHeld','returnGames','returnGamesWon'];
  const players=ids.map(playerId=>({playerId,...Object.fromEntries(fields.map(k=>[k,0]))}));
  const byId=new Map(players.map(p=>[p.playerId,p]));
  const teamStats=[0,1].map(team=>({team,...Object.fromEntries(fields.map(k=>[k,0])),pointsWon:0}));
  function add(id,key){const p=byId.get(id);if(!p)throw Error('Unknown point participant');p[key]++;teamStats[side(id)][key]++;}
  for(const e of events){
    const s=e.serverId,r=e.receiverId,w=e.winnerTeam,serverTeam=side(s);
    teamStats[w].pointsWon++;
    add(s,'servicePoints');add(r,'returnPoints');
    add(w===serverTeam?s:r,w===serverTeam?'servicePointsWon':'returnPointsWon');
    if(e.firstIn){add(s,'firstServesIn');if(w===serverTeam)add(s,'firstServePointsWon');}
    else {add(s,'secondServePoints');if(w===serverTeam)add(s,'secondServePointsWon');}
    const field={ace:'aces',doubleFault:'doubleFaults',winner:'rallyWinners',forcedError:'forcedErrors',unforcedError:'unforcedErrors'}[e.outcome];
    if(!field)throw Error('Unknown outcome');
    add(e.actorId,field);
    if(e.outcome==='ace'||e.outcome==='winner')add(e.actorId,'winners');
    for(const id of e.netPlayers){add(id,'netPoints');if(side(id)===w)add(id,'netPointsWon');}
    if(e.breakPoint){add(s,'breakPointsFaced');add(r,'breakPointsOpportunities');add(w===serverTeam?s:r,w===serverTeam?'breakPointsSaved':'breakPointsConverted');}
    if(e.phase==='game'&&e.after.games[w]===e.games[w]+1){
      add(s,'serviceGames');teamStats[1-serverTeam].returnGames++;
      // Both receiving partners share the return game; individual return-game
      // count is credited to the team only, not the last point's receiver.
      if(w===serverTeam)add(s,'serviceGamesHeld');else teamStats[w].returnGamesWon++;
    }
  }
  // Remove individual return-game fields rather than publish misleading zeroes.
  for(const p of players){delete p.returnGames;delete p.returnGamesWon;}
  return {players,teams:teamStats};
}
module.exports={simulateDoubles,aggregateStatistics};
