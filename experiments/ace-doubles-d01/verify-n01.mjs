import {nationalSinglesAccess} from '../../src/lib/nationalSinglesAccess.mjs';
function verifyN01(access){
 const fixture={engine_competition_id:'c'},slot={discipline:'singles',status:'scheduled',engine_match_id:'m',engine_doubles_match_id:null,home_players:{player1_id:'home'},away_players:{player1_id:'away'}};
 const assert=(b,m)=>{if(!b)throw Error(m)};
 let positive=0,negative=0;
 for(const status of ['scheduled','in_progress','completed'])for(const player of ['home','away','captain','other',null]){
  const r=access(fixture,{...slot,status},player,true);assert(r?.matchId==='m'&&r.canView,'exact match');assert(r.own===(player==='home'||player==='away'),'own only');assert(r.preMatch===(status==='scheduled'&&r.own),'pre-match');positive++;
 }
 for(const change of [{discipline:'doubles'},{engine_match_id:null},{engine_doubles_match_id:'d'},{status:'walkover'},{status:'cancelled_dead_rubber'},{status:'cancelled'},{status:'pending'},{home_players:{player1_id:'away'}},{home_players:{player1_id:'home',player2_id:'other'}},{away_players:{}},{engine_match_id:''}]){
  assert(access(fixture,{...slot,...change},'home',true)===null,'invalid slot');negative++;
 }
 for(const [f,revealed] of [[fixture,false],[null,true],[{},true]]){assert(access(f,slot,'home',revealed)===null,'invalid fixture/reveal');negative++;}
 return {validAccessCases:positive,rejectedCases:negative};
}
console.log('N01 checks PASS',verifyN01(nationalSinglesAccess));
