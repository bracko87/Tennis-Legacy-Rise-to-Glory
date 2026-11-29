'use strict';
const assert=require('node:assert/strict'),{inspect,requiredSteps,requiredApprovals}=require('./final-acceptance-review.cjs'),{requiredWorkflows,requiredEvidence}=require('./release-readiness-review.cjs');
const sha='a'.repeat(40),copy=x=>JSON.parse(JSON.stringify(x));
const input={schema:'ace-final-acceptance-evidence-v1',release:{schema:'ace-release-evidence-v1',candidate_sha:sha,branch:'project-ace',workflows:requiredWorkflows.map((name,i)=>({name,id:i+1,head_sha:sha,head_branch:'project-ace',status:'completed',conclusion:'success'})),evidence:[]},postgres_jobs:[{id:20,run_id:2,head_sha:sha,name:'postgres-review',status:'completed',conclusion:'success',steps:requiredSteps.map(name=>({name,status:'completed',conclusion:'success'}))}],approvals:[]};
const full=inspect(input);assert.equal(full.technical_status,'isolated_acceptance_reported_pass');assert.equal(full.source_access_authorized,false);assert.equal(full.production_ready,false);assert.equal(full.approvalChecks.length,2);
for(const name of ['Integrated tournament checkpoint and ranking persistence','Restored integrated replay checkpoint verification','Real Chromium isolated acceptance']){
 const x=copy(input);x.postgres_jobs[0].steps=x.postgres_jobs[0].steps.filter(s=>s.name!==name);assert.equal(inspect(x).technical_status,'isolated_acceptance_incomplete');assert.ok(inspect(x).blockers.some(s=>s.name===name&&s.status==='missing'));
}
for(const patch of [{head_sha:'b'.repeat(40)},{run_id:999},{status:'in_progress',conclusion:null},{conclusion:'failure'}]){
 const x=copy(input);Object.assign(x.postgres_jobs[0],patch);assert.equal(inspect(x).technical_status,'isolated_acceptance_incomplete');
}
for(const patch of [{status:'completed',conclusion:'skipped'},{status:'in_progress',conclusion:null}]){
 const x=copy(input);Object.assign(x.postgres_jobs[0].steps[2],patch);assert.equal(inspect(x).technical_status,'isolated_acceptance_incomplete');
}
const empty=copy(input);empty.postgres_jobs=[];assert.equal(inspect(empty).technical_status,'isolated_acceptance_incomplete');
const supplied=copy(input);supplied.approvals=requiredApprovals.map(kind=>({kind,status:'supplied_for_manual_review',candidate_sha:sha,artifact_sha256:'c'.repeat(64),reference:'synthetic approval'}));supplied.release.evidence=requiredEvidence.map(kind=>({kind,status:'supplied_for_manual_review',candidate_sha:sha,artifact_sha256:'d'.repeat(64),reference:'synthetic evidence'}));
const all=inspect(supplied);assert.equal(all.activation_authorized,false);assert.equal(all.source_access_authorized,false);assert.equal(all.status,'production_blocked');assert.ok(all.approvalChecks.every(a=>a.status==='manual_verification_required'));
const stale=copy(supplied);stale.approvals[0].candidate_sha='b'.repeat(40);assert.throws(()=>inspect(stale),/Stale/);
const fake=copy(supplied);fake.approvals[0].status='approved';assert.throws(()=>inspect(fake));
const dup=copy(input);dup.postgres_jobs[0].steps.push(dup.postgres_jobs[0].steps[0]);assert.throws(()=>inspect(dup));
console.log('PASS final acceptance: candidate-bound job/step receipts, persistence and recovery gates, missing/skipped/stale/failed evidence, independent restore and reference approvals, permanent production block');
