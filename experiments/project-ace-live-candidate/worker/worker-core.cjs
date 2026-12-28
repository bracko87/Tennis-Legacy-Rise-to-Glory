'use strict';
// Trusted server-side library. Never expose an endpoint accepting client checkpoints.
// Host must verify worker identity, match reservation, lease fence and atomic CAS.
const engine=require('./engine.cjs');
const stats=require('./official-statistics.cjs');
const {createHash}=require('node:crypto');
const VERSION='ace-official-career-review-0.8.2';
const REBALANCE_VERSION='ace-official-career-rebalance-0.9.0';
const supportedVersions=new Set([VERSION,REBALANCE_VERSION]);
const neutral={environment:'indoor',temperatureC:21,windKmh:0,precipitation:'none'};
function canonical(v){if(v===null||typeof v==='string'||typeof v==='boolean')return JSON.stringify(v);if(typeof v==='number'&&Number.isFinite(v))return JSON.stringify(v);if(Array.isArray(v))return '['+v.map(canonical).join(',')+']';if(v&&typeof v==='object'&&Object.getPrototypeOf(v)===Object.prototype)return '{'+Object.keys(v).sort().map(k=>JSON.stringify(k)+':'+canonical(v[k])).join(',')+'}';throw Error('Non-JSON checkpoint value');}
const digest=v=>createHash('sha256').update(canonical(v)).digest('hex');
function wrap(matchId,revision,state){if(typeof matchId!=='string'||!matchId||!Number.isSafeInteger(revision)||revision<0||!supportedVersions.has(state?.version))throw Error('Invalid worker envelope');const out={matchId,revision,state};return {...out,sha256:digest(out)};}
function verify(checkpoint,expected){const {matchId,revision,state,sha256}=checkpoint;const x=wrap(matchId,revision,state);if(x.sha256!==sha256||expected.matchId!==matchId||expected.revision!==revision||expected.sha256!==sha256)throw Error('Checkpoint identity, revision or digest mismatch');return x;}
function start(matchId,options){return wrap(matchId,0,engine.createMatch({...options,version:options.version??VERSION,weather:neutral}));}
function advance(checkpoint,expected,coaching=[]){const x=verify(checkpoint,expected);if(x.state.status==='completed')throw Error('Match already complete');if(!Array.isArray(coaching)||coaching.length>2||new Set(coaching.map(c=>c.side)).size!==coaching.length)throw Error('Invalid coaching batch');let s=x.state;for(const c of coaching)s=engine.queueTactics(s,c.side,c.patch);s=engine.stepGame(s);return wrap(x.matchId,x.revision+1,s);}
function project(checkpoint,expected){const x=verify(checkpoint,expected),s=x.state;if(s.status!=='completed'||![0,1].includes(s.winner))throw Error('Match not complete');const points=s.events.filter(e=>e.kind==='point'), st=stats.calculate(points),sets=s.completedSets.map((v,i)=>({set_number:i+1,player1_games:v.games[0],player2_games:v.games[1],player1_tiebreak_points:v.tiebreak?.[0]??null,player2_tiebreak_points:v.tiebreak?.[1]??null}));if(points.length!==s.totalPoints||st[0].total_points_won+st[1].total_points_won!==s.totalPoints||st[0].first_serves_total+st[1].first_serves_total!==s.totalPoints)throw Error('Invalid replay statistics');return {matchId:x.matchId,revision:x.revision,checkpointSha256:x.sha256,sets,stats:st,games:sets.reduce((n,v)=>n+v.player1_games+v.player2_games,0),points:s.totalPoints,winner:s.winner,weather:s.players[0].officialHealth.weather};}
module.exports={VERSION,REBALANCE_VERSION,start,wrap,advance,project,digest};
