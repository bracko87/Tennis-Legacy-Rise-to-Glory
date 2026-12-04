import profile from './profile.cjs';
import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';
// rpc must be injected by a trusted server; never bundle this worker in the website.
export async function tickDoubles(rpc){
 const job=await rpc('ace_doubles_claim_candidate_v1',{});
 if(!job)return {status:'idle'};
 const s=job.snapshot;
 if(!s||s.match_id!==job.match_id||!job.token||!Array.isArray(s.teams)||s.teams.length!==2||!Array.isArray(s.teamIds)||s.teamIds.length!==2)throw Error('Invalid snapshot');
 const result=profile.simulateProfileDoubles(s);
 const ids=s.teams.flat().map(p=>p.id);
 const archive={match_id:job.match_id,version:result.version,rules:s.rules,scores:result.scores,events:result.events};
 const m={match_id:job.match_id,match_status:'completed',team1_id:s.teamIds[0],team2_id:s.teamIds[1],winner_team_id:s.teamIds[result.winnerTeam],team1_player1_id:ids[0],team1_player2_id:ids[1],team2_player1_id:ids[2],team2_player2_id:ids[3],set_scores:result.scores};
 if(!readDoublesReplay(m,archive))throw Error('Full replay validation failed');
 return rpc('ace_doubles_commit_candidate_v1',{p_match_id:job.match_id,p_token:job.token,p_archive:archive});
}
