'use strict';
const {simulateProfileDoubles}=require('./profile.cjs');
function prepareNationalDoubles(snapshot,simulate){
  const fail=m=>{throw Error(m)};
  const {fixture,slot,match,teams,profiles,rules,seed,admission}=snapshot??{};
  const id=v=>typeof v==='string'&&v.trim().length>0;
  if(!fixture||!slot||!match||!Array.isArray(teams)||teams.length!==2||!Array.isArray(profiles)||profiles.length!==4)fail('Incomplete snapshot');
  if(!id(fixture.id)||!id(slot.id)||!id(match.id)||!id(fixture.engine_competition_id)||!id(fixture.home_association_id)||!id(fixture.away_association_id)||fixture.home_association_id===fixture.away_association_id)fail('Invalid fixture identity');
  if(!['ready','in_progress'].includes(fixture.status)||slot.status!=='scheduled'||match.status!=='scheduled'||slot.discipline!=='doubles'||match.schedule_reason!=='national_team')fail('Not a playable national doubles match');
  if(slot.fixture_id!==fixture.id||slot.engine_doubles_match_id!==match.id||slot.engine_match_id!=null||match.competition_id!==fixture.engine_competition_id)fail('Mismatched fixture or engine identity');
  if(!admission||admission.lineupsRevealed!==true||admission.schedulerCleared!==true||admission.tacticsLocked!==true||admission.alreadyPrepared!==false)fail('Admission not cleared');
  if(!id(match.team1_id)||!id(match.team2_id)||match.team1_id===match.team2_id)fail('Invalid teams');
  const expected=[[slot.home_player1_id,slot.home_player2_id],[slot.away_player1_id,slot.away_player2_id]],flat=expected.flat();
  if(flat.some(x=>!id(x))||new Set(flat).size!==4)fail('Invalid lineup');
  for(let i=0;i<2;i++){
    const t=teams[i];
    if(!t||t.id!==match['team'+(i+1)+'_id']||t.competition_id!==match.competition_id||t.entry_source!=='national_team'||t.status!=='active'||t.player1_id!==expected[i][0]||t.player2_id!==expected[i][1])fail('Team order or lineup mismatch');
  }
  if(profiles.some(x=>!x||!flat.includes(x.id))||new Set(profiles.map(x=>x.id)).size!==4)fail('Invalid player snapshot');
  if(!rules||typeof rules.noAd!=='boolean'||!['matchTiebreak','fullSet'].includes(rules.decidingSet)||!Number.isInteger(rules.firstServer)||!Array.isArray(rules.decidingReceiver))fail('Explicit format required');
  const result=simulate({teams:expected.map(t=>t.map(id=>profiles.find(p=>p.id===id))),surface:snapshot.surface,chemistry:snapshot.chemistry,seed,rules});
  const winner_team_id=match['team'+(result.winnerTeam+1)+'_id'];
  const archive={match_id:match.id,version:result.version,rules:JSON.parse(JSON.stringify(rules)),scores:result.scores,events:result.events};
  return {mode:'precalculated',fixture_id:fixture.id,slot_id:slot.id,match_id:match.id,winner_team_id,expected_winner_association_id:result.winnerTeam===0?fixture.home_association_id:fixture.away_association_id,sets_played:result.scores.length,games_played:result.scores.filter(s=>s.type==='set').reduce((n,s)=>n+s.score[0]+s.score[1],0),archive};
}
module.exports={prepareNationalDoubles:snapshot=>prepareNationalDoubles(snapshot,simulateProfileDoubles)};
