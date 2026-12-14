import test from 'node:test';
import assert from 'node:assert/strict';
import {makePostbackHandler} from '../supabase/functions/tennis-vote-postback/handler.mjs';
const token='00000000-0000-4000-8000-000000000001',secret='fixture-only-long-secret',now=Date.parse('2026-12-13T10:00:00Z');
const form={secret,voted:'1',userid:token,reset:String((now+12*3600000)/1000),userip:'192.0.2.1'};
const req=(data=form,options={})=>new Request('https://fixture.invalid/postback?provider=arena_top100',{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams(data),...options});
test('successful Arena callback sends only verified provider token and reset to RPC',async()=>{
 const calls=[];const handle=makePostbackHandler({arenaSecret:secret,now:()=>now,record:async args=>{calls.push(args);return {status:'verified'}}});
 const response=await handle(req());
 assert.equal(response.status,200);assert.deepEqual(await response.json(),{status:'verified'});
 assert.deepEqual(calls,[{p_provider:'arena_top100',p_token:token,p_next_vote_at:new Date(now+12*3600000).toISOString(),p_external_event_id:null}]);
});
test('no client vote assertions, test callbacks, bad credentials, duplicate fields or invalid reset reach ledger',async()=>{
 let calls=0;const handle=makePostbackHandler({arenaSecret:secret,now:()=>now,record:async()=>{calls++;return {status:'verified'}}});
 for(const data of [{...form,secret:'TEST'},{...form,secret:'bad'},{...form,userid:'fake'},{...form,reset:'0'},{...form,voted:'2'}])assert.ok((await handle(req(data))).status>=400);
 assert.equal((await handle(req({...form,voted:'0'}))).status,200);
 const repeated=new URLSearchParams(form);repeated.append('userid',token);assert.equal((await handle(req(repeated))).status,400);
 assert.equal((await handle(new Request('https://fixture.invalid/postback?provider=arena_top100'))).status,405);
 assert.equal((await handle(req(form,{headers:{'content-type':'application/x-www-form-urlencoded',origin:'https://tennislegacygame.com'}}))).status,403);
 assert.equal(calls,0);
});
test('missing configuration and provider error fail closed; duplicate callback is acknowledged',async()=>{
 const absent=makePostbackHandler({record:async()=>{throw Error('must not call')}});
 assert.equal((await absent(req())).status,503);
 for(const [result,status] of [['duplicate',200],['disabled',503],['invalid_intent',200],['unexpected',503]]){
  const handle=makePostbackHandler({arenaSecret:secret,now:()=>now,record:async()=>({status:result})});
  assert.equal((await handle(req())).status,status);
 }
 const fail=makePostbackHandler({arenaSecret:secret,now:()=>now,record:async()=>{throw Error('internal fixture secret')}});
 assert.deepEqual(await (await fail(req())).json(),{status:'unavailable'});
});

import {createHmac} from 'node:crypto';
const chartsListing='tennis-legacy-rise-to-glory';
const vote={event:'vote',vote_id:'fixture-vote-1',nonce:'fixture-nonce',listing:chartsListing,incentive:token,voted_at:now/1000,next_vote_at:now/1000+43200,site:'webgamecharts.com',test:false};
function chartReq(v=vote,{ts=String(now/1000),signSecret=secret,raw,signature}={}){
 const body=raw??JSON.stringify(v);
 return new Request('https://fixture.invalid/postback?provider=webgamecharts',{method:'POST',headers:{'content-type':'application/json','x-toplist-event':'vote','x-toplist-timestamp':ts,'x-toplist-signature':signature??'sha256='+createHmac('sha256',signSecret).update(ts+'.'+body).digest('hex')},body});
}
test('Web Game Charts verifies exact signed bytes and passes opaque event ID for deduplication',async()=>{
 const calls=[];const handle=makePostbackHandler({chartsSecret:secret,chartsListing,now:()=>now,record:async args=>{calls.push(args);return {status:calls.length===1?'verified':'duplicate_event'}}});
 assert.deepEqual(await (await handle(chartReq())).json(),{status:'verified'});
 assert.deepEqual(await (await handle(chartReq())).json(),{status:'duplicate_event'});
 assert.deepEqual(calls[0],{p_provider:'webgamecharts',p_token:token,p_next_vote_at:new Date(now+43200000).toISOString(),p_external_event_id:'fixture-vote-1'});
});
test('Web Game Charts rejects forged, stale, wrong-listing and malformed callbacks; test deliveries never earn receipts',async()=>{
 let calls=0;const handle=makePostbackHandler({chartsSecret:secret,chartsListing,now:()=>now,record:async()=>{calls++;return {status:'verified'}}});
 for(const r of [chartReq(vote,{signSecret:'wrong'}),chartReq(vote,{ts:String(now/1000-301)}),chartReq({...vote,listing:'another-game'}),chartReq({...vote,site:'other.invalid'}),chartReq({...vote,test:'false'}),chartReq({...vote,incentive:'fake'}),chartReq({...vote,vote_id:''}),chartReq({...vote,voted_at:String(now/1000)}),chartReq(vote,{raw:'not-json'})])assert.ok((await handle(r)).status>=400);
 assert.deepEqual(await (await handle(chartReq({...vote,test:true,incentive:'test-player'}))).json(),{status:'ignored'});
 assert.deepEqual(await (await handle(chartReq({...vote,incentive:null}))).json(),{status:'ignored'});
 assert.equal(calls,0);
});
test('Web Game Charts is unconfigured by default and cannot bypass disabled roster',async()=>{
 const absent=makePostbackHandler({record:async()=>{throw Error('must not call')}});
 assert.equal((await absent(chartReq())).status,503);
 const disabled=makePostbackHandler({chartsSecret:secret,chartsListing,now:()=>now,record:async()=>({status:'provider_disabled'})});
 assert.deepEqual(await (await disabled(chartReq())).json(),{status:'disabled'});
});

const radarSecret='a'.repeat(64),radarVote={event:'vote',site:'browsergameradar.com',listing:'tennis-legacy-rise-to-glory',incentive:token,vote_id:'00000000-0000-4000-8000-000000000002',voted_at:now/1000,test:false};
function radarReq(v=radarVote,signSecret=radarSecret){
 const body=JSON.stringify(v),ts=String(now/1000);
 return new Request('https://fixture.invalid/postback?provider=browsergameradar',{method:'POST',headers:{'content-type':'application/json','x-toplist-event':'vote','x-toplist-timestamp':ts,'x-toplist-signature':'sha256='+createHmac('sha256',signSecret).update(ts+'.'+body).digest('hex')},body});
}
test('Radar accepted-ballot receipt uses correct provider and UTC reset, not rolling 24 hours',async()=>{
 const calls=[];const handle=makePostbackHandler({radarSecret,now:()=>now,record:async args=>{calls.push(args);return {status:calls.length===1?'verified':'duplicate'}}});
 assert.deepEqual(await (await handle(radarReq())).json(),{status:'verified'});
 assert.deepEqual(await (await handle(radarReq())).json(),{status:'duplicate'});
 assert.deepEqual(calls[0],{p_provider:'browsergameradar',p_token:token,p_next_vote_at:'2026-12-14T00:00:00.000Z',p_external_event_id:radarVote.vote_id});
});
test('Radar rejects wrong key/site/listing, demo/test receipts and malformed vote IDs',async()=>{
 let calls=0;const handle=makePostbackHandler({radarSecret,now:()=>now,record:async()=>{calls++;return {status:'verified'}}});
 for(const r of [radarReq(radarVote,'b'.repeat(64)),radarReq({...radarVote,site:'webgamecharts.com'}),radarReq({...radarVote,listing:'other-game'}),radarReq({...radarVote,vote_id:'invalid'})])assert.ok((await handle(r)).status>=400);
 assert.deepEqual(await (await handle(radarReq({...radarVote,test:true}))).json(),{status:'ignored'});
 assert.equal(calls,0);
 assert.equal((await makePostbackHandler({record:async()=>{throw Error('not called')}})(radarReq())).status,503);
});
