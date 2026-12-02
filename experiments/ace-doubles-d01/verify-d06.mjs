import national from './national-adapter.cjs';
import {nationalDoublesOverview} from '../../src/lib/nationalDoublesOverview.mjs';
import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';
function verifyD06(prepare,overview,readReplay){
 const eq=(a,b,m)=>{if(JSON.stringify(a)!==JSON.stringify(b))throw Error(m)};
 const skills={serve:65,return_skill:65,volley:65,forehand:65,backhand:65,movement:65,stamina:65,focus:65,smash:65,fatigue:0};
 const fixture={id:'f',engine_competition_id:'c',home_association_id:'h',away_association_id:'a',status:'ready'};
 const slot={id:'s',fixture_id:'f',slot_order:3,discipline:'doubles',status:'scheduled',engine_match_id:null,engine_doubles_match_id:'m',home_player1_id:'p1',home_player2_id:'p2',away_player1_id:'p3',away_player2_id:'p4'};
 const match={id:'m',competition_id:'c',team1_id:'t1',team2_id:'t2',status:'scheduled',schedule_reason:'national_team'};
 const teams=[{id:'t1',competition_id:'c',entry_source:'national_team',status:'active',player1_id:'p1',player2_id:'p2'},{id:'t2',competition_id:'c',entry_source:'national_team',status:'active',player1_id:'p3',player2_id:'p4'}];
 const profiles=['p1','p2','p3','p4'].map(id=>({id,skills:{...skills}}));
 const base={fixture,slot,match,teams,profiles,surface:'hard',rules:{noAd:true,decidingSet:'matchTiebreak',firstServer:0,decidingReceiver:[0,0]},seed:1,admission:{lineupsRevealed:true,schedulerCleared:true,tacticsLocked:true,alreadyPrepared:false}};
 let home=0,away=0,frames=0;
 for(let seed=0;seed<500;seed++){
  const input={...base,seed},before=JSON.stringify(input),result=prepare(input);
  eq(JSON.stringify(input),before,'input unchanged');eq(prepare(input),result,'determinism');
  eq(result.mode,'precalculated','mode');
  const winner=result.winner_team_id==='t1'?'h':'a';eq(result.expected_winner_association_id,winner,'association');
  if(winner==='h')home++;else away++;
  const row={...slot,status:'completed',winner_association_id:winner,home_players:{player1_id:'p1',player2_id:'p2'},away_players:{player1_id:'p3',player2_id:'p4'}};
  const v=overview(fixture,row),replay=readReplay(v,result.archive);
  if(!replay)throw Error('national archive invalid');
  frames+=replay.frames.length;
  eq(replay.scores,result.archive.scores,'scores');
  eq(overview(fixture,{...row,status:'scheduled'}),null,'no early overview');
  eq(overview(fixture,{...row,winner_association_id:'alien'}),null,'wrong winner');
  eq(readReplay(v,{...result.archive,match_id:'other'}),null,'wrong archive');
 }
 let rejected=0;
 const changes=[x=>x.slot.discipline='singles',x=>x.slot.status='cancelled_dead_rubber',x=>x.match.status='completed',x=>x.match.status='walkover',x=>x.fixture.status='completed',x=>x.slot.engine_doubles_match_id='other',x=>x.match.competition_id='other',x=>x.teams.reverse(),x=>x.teams[0].player2_id='p3',x=>x.slot.away_player2_id='p1',x=>x.admission.lineupsRevealed=false,x=>x.admission.schedulerCleared=false,x=>x.admission.tacticsLocked=false,x=>x.admission.alreadyPrepared=true,x=>delete x.rules,x=>x.profiles[0].id='other',x=>x.match.schedule_reason='ordinary',x=>x.slot.engine_match_id='singles'];
 for(const mutate of changes){const x=JSON.parse(JSON.stringify(base));mutate(x);let denied=false;try{prepare(x)}catch{denied=true}if(!denied)throw Error('invalid admission');rejected++;}
 if(!home||!away)throw Error('winner coverage');
 return {matches:500,home,away,frames,invalidAdmissionRejected:rejected,invalidOverviewOrArchiveRejected:1500};
}
console.log('D06 checks PASS',verifyD06(national.prepareNationalDoubles,nationalDoublesOverview,readDoublesReplay));
