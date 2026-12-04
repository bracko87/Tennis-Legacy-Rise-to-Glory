import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';
// Verify the release artifact before importing executable model sources.
// These are the exact reviewed Git blob identities, not secrets.
const manifest=Object.freeze({'engine.cjs':'04faa6a59a0d0fd565498fdc8c01241d0088347e','profile.cjs':'89ed6a13dbf962e64651a7f75ac9ed90b27b55ce','balance-review.cjs':'2d488086b4152cce3fab8d9bd6fcf03a956072b3'});
export function verifyModelArtifacts(read=name=>readFileSync(new URL(name,import.meta.url))){
 for(const [name,expected] of Object.entries(manifest)){
  const bytes=read(name);const digest=createHash('sha1').update('blob '+bytes.length+'\0').update(bytes).digest('hex');
  if(digest!==expected)throw Error('Unreviewed model artifact: '+name);
 }
}
verifyModelArtifacts();
const require=createRequire(import.meta.url);
const models=Object.freeze({'d02-experimental-1':require('./profile.cjs').simulateProfileDoubles,'d02-balance-review-2-moderated':require('./balance-review.cjs').simulateModeratedDoubles});
export async function tickVersionedDoubles(rpc){
 const job=await rpc('ace_doubles_claim_versioned_candidate_v1',{});
 if(!job)return {status:'idle'};
 const s=job.snapshot;
 if(!s||s.match_id!==job.match_id||!job.token||!Array.isArray(s.teams)||s.teams.length!==2||!Array.isArray(s.teamIds)||s.teamIds.length!==2)throw Error('Invalid snapshot');
 if(!Object.hasOwn(models,job.profile_model))throw Error('Unsupported reserved model');
 const result=models[job.profile_model](s);
 if(result.profileModel!==job.profile_model)throw Error('Model identity mismatch');
 const ids=s.teams.flat().map(p=>p.id);
 const archive={match_id:job.match_id,version:result.version,rules:s.rules,scores:result.scores,events:result.events};
 const m={match_id:job.match_id,match_status:'completed',team1_id:s.teamIds[0],team2_id:s.teamIds[1],winner_team_id:s.teamIds[result.winnerTeam],team1_player1_id:ids[0],team1_player2_id:ids[1],team2_player1_id:ids[2],team2_player2_id:ids[3],set_scores:result.scores};
 if(!readDoublesReplay(m,archive))throw Error('Full replay validation failed');
 return rpc('ace_doubles_commit_versioned_candidate_v1',{p_match_id:job.match_id,p_token:job.token,p_profile_model:job.profile_model,p_archive:archive});
}
