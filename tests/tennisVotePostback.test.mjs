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
