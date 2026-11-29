'use strict';
// The worker recomputes deterministic proposals; PostgreSQL provides the
// revision boundary. This is not an untrusted-caller validation interface.
const {connection}=require('./postgres-store.cjs'),{replay}=require('./legacy-tournament-replay-review.cjs'),weekly=require('./legacy-weekly-ranking-review.cjs'),{digest}=require('./shadow-comparison.cjs');
const check=(x,m)=>{if(!x)throw Error(m)},copy=x=>JSON.parse(JSON.stringify(x));
const lit=x=>"convert_from(decode('"+Buffer.from(String(x),'utf8').toString('base64')+"','base64'),'UTF8')";
const json=x=>lit(JSON.stringify(x))+'::jsonb';
const key=x=>typeof x==='string'&&/^[a-zA-Z0-9_-]{1,80}$/.test(x);
function open(id,env=process.env){
 check(env.ACE_INTEGRATED_REPLAY==='disposable-ci-only'&&key(id),'Explicit disposable integrated replay opt-in required');
 const db=connection(env);
 const q=async(fn,args)=>{const raw=await db.sql('SELECT ace_integrated_replay_fixture.'+fn+'('+args.join(',')+');');return raw?JSON.parse(raw):null;};
 const read=()=>q('load',[lit(id)]);
 async function advance(expected,requestId,request){
  check(Number.isSafeInteger(expected)&&expected>=-1&&key(requestId)&&request&&['initialize','append','publish'].includes(request.kind),'Invalid checkpoint request');
  request=copy(request);
  const prior=await q('lookup_request',[lit(id),lit(requestId)]);
  if(prior){check(digest(prior.request)===digest(request),'Conflicting request replay');return {status:'already_committed',revision:prior.revision};}
  const current=await read();
  if((current?.revision??-1)!==expected){
   // A matching request may have committed between the first lookup and read.
   const raced=await q('lookup_request',[lit(id),lit(requestId)]);
   if(raced){check(digest(raced.request)===digest(request),'Conflicting request replay');return {status:'already_committed',revision:raced.revision};}
   const err=Error('Revision conflict');err.code='ACE_REVISION_CONFLICT';throw err;
  }
  let p;
  if(request.kind==='initialize'){
   check(current===null&&request.initial_ranking?.schema==='ace-legacy-weekly-ranking-inventory-v1','Initial review inventory required');
   p={schema:'ace-integrated-persistent-review-v1',production_ready:false,activation_authorized:false,source:request.source,config:request.config,initial_ranking:request.initial_ranking,steps:[],tournament:replay(request.source,request.config,[]),ranking:null,clock:null};
  }else{
   check(current!==null,'Checkpoint not initialized');p=copy(current.payload);
   check(digest(replay(p.source,p.config,p.steps))===digest(p.tournament),'Stored tournament replay mismatch');
   if(request.kind==='append'){
    check(p.tournament.status==='partial_review','Tournament already complete');
    p.steps.push(request.step);p.tournament=replay(p.source,p.config,p.steps);
   }else{
    check(p.tournament.status==='completed_review','Complete tournament required');
    check(p.clock===null||request.clock.game_second>=p.clock.game_second,'Ranking clock rollback');
    const proposal=weekly.prepare(p.source,p.config,p.steps);
    p.ranking=weekly.apply(p.source,p.config,p.steps,proposal.import_sha256,p.ranking?.state??p.initial_ranking,request.clock);
    p.clock=request.clock;
   }
  }
  return q('commit_checkpoint',[lit(id),expected,lit(requestId),json(request),json(p)]);
 }
 return {read,advance};
}
module.exports={open};
