'use strict';
// Offline evidence inspection only. Never grants source access or activation.
const {review}=require('./release-readiness-review.cjs'),{digest}=require('./shadow-comparison.cjs');
const requiredSteps=['Verify disposable PostgreSQL version and matching container clients','Install isolated review schema','Integrated tournament checkpoint and ranking persistence','Native database worker integration','Read-only production integration inventory rehearsal','Read-only Legacy tournament extraction rehearsal','Isolated match permission hardening rehearsal','Isolated follow-up persistence experiment','Disposable shared scheduling authority experiment','Network-isolated legacy capture SQL rehearsal','Real Chromium isolated acceptance','Existing Legacy replay modal acceptance with isolated RPC fixture','Disposable database backup and isolated recovery rehearsal','Restored integrated replay checkpoint verification','Read-only restored catalog negative control'];
const requiredApprovals=['private_isolated_restore','metadata_only_reference_capture'];
const check=(x,m)=>{if(!x)throw Error(m)};
const sha=x=>typeof x==='string'&&/^[a-f0-9]{64}$/.test(x);
function inspect(input){
 check(input?.schema==='ace-final-acceptance-evidence-v1','Invalid final acceptance evidence');
 const release=review(input.release);
 check(Array.isArray(input.postgres_jobs)&&Array.isArray(input.approvals),'Complete job and approval inventories required');
 const run=input.release.workflows.find(x=>x.name==='Ace isolated PostgreSQL review');
 check(input.postgres_jobs.length<=1,'Ambiguous PostgreSQL job receipt');
 const job=input.postgres_jobs[0];
 const validStatus=x=>['queued','in_progress','completed','waiting','pending','requested'].includes(x.status)&&(x.status==='completed'?['success','failure','cancelled','skipped','timed_out','neutral','action_required','stale','startup_failure'].includes(x.conclusion):x.conclusion===null);
 if(job){
  check(Number.isSafeInteger(job.id)&&job.id>0&&Number.isSafeInteger(job.run_id)&&job.run_id>0&&job.name==='postgres-review'&&Array.isArray(job.steps)&&typeof job.head_sha==='string'&&/^[a-f0-9]{40}$/.test(job.head_sha)&&validStatus(job),'Invalid PostgreSQL job receipt');
  const names=new Set();
  for(const step of job.steps){check(typeof step.name==='string'&&!names.has(step.name)&&validStatus(step),'Invalid or duplicate job step');names.add(step.name);}
 }
 const linked=!!(run&&job&&job.run_id===run.id&&job.head_sha===input.release.candidate_sha&&run.head_sha===input.release.candidate_sha&&run.head_branch===input.release.branch);
 const steps=requiredSteps.map(name=>{const s=job?.steps.find(x=>x.name===name);return {name,status:!job?'missing':!linked?'wrong_candidate':!s?'missing':s.status!=='completed'?'pending':s.conclusion==='success'?'reported_pass':'failed'};});
 const approvals=new Map();
 for(const a of input.approvals){
  check(requiredApprovals.includes(a.kind)&&!approvals.has(a.kind)&&['missing','supplied_for_manual_review'].includes(a.status),'Invalid approval receipt');
  if(a.status==='supplied_for_manual_review')check(a.candidate_sha===input.release.candidate_sha&&sha(a.artifact_sha256)&&typeof a.reference==='string'&&a.reference.trim().length>0&&a.reference.length<=200,'Stale or invalid approval receipt');
  else check(a.candidate_sha==null&&a.artifact_sha256==null&&a.reference==null,'Unexpected missing approval metadata');
  approvals.set(a.kind,a);
 }
 const approvalChecks=requiredApprovals.map(kind=>({kind,status:approvals.get(kind)?.status==='supplied_for_manual_review'?'manual_verification_required':'missing'}));
 const technical=release.technical_status==='isolated_ci_reported_pass'&&linked&&job.status==='completed'&&job.conclusion==='success'&&steps.every(s=>s.status==='reported_pass');
 const blockers=[...release.blockers,...steps.filter(s=>s.status!=='reported_pass').map(s=>({kind:'postgres_step',name:s.name,status:s.status})),...approvalChecks.map(s=>({kind:'source_approval',name:s.kind,status:s.status}))];
 if(!linked||job.status!=='completed'||job.conclusion!=='success')blockers.push({kind:'postgres_job',name:'postgres-review',status:!job?'missing':!linked?'wrong_candidate':job.status!=='completed'?'pending':'failed'});
 return {schema:'ace-final-acceptance-review-v1',candidate_sha:release.candidate_sha,review_only:true,production_ready:false,activation_authorized:false,source_access_authorized:false,technical_status:technical?'isolated_acceptance_reported_pass':'isolated_acceptance_incomplete',status:'production_blocked',steps,approvalChecks,blockers,evidence_sha256:digest(input),limitations:['Offline supplied receipts require independent verification','No authentic restore, reference capture or official authority inferred from tests','No source access or release authorization can be granted by this utility']};
}
if(require.main===module){const fs=require('node:fs');try{check(process.argv.length===3,'Usage: final-acceptance-review.cjs evidence.json');console.log(JSON.stringify(inspect(JSON.parse(fs.readFileSync(process.argv[2],'utf8'))),null,2));}catch(e){console.error(e.message);}process.exitCode=2;}
module.exports={inspect,requiredSteps,requiredApprovals};
