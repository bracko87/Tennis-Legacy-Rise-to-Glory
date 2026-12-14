import test from 'node:test'
import assert from 'node:assert/strict'
import {makeHandler} from '../supabase/functions/tennis-vote-claim/handler.mjs'
const A='00000000-0000-4000-8000-000000000001',B='00000000-0000-4000-8000-000000000002',K='00000000-0000-4000-8000-000000000003'
function fixture(){
 const calls=[]
 const handler=makeHandler({
  authenticate:async token=>token==='valid'?{id:A,email_confirmed_at:'now'}:token==='guest'?{id:B,is_anonymous:true,email_confirmed_at:'now'}:null,
  call:async(name,args)=>{calls.push({name,args});return name==='tennis_vote_set_suspension_v1'?true:{status:'ok'}},
  adminLookup:async id=>id===A,
  readAdmin:async id=>({user_id:id}),
 })
 const request=(body,token='valid',origin='https://tennislegacygame.com')=>handler(new Request('https://fixture.invalid',{method:'POST',headers:{authorization:'Bearer '+token,origin},body:JSON.stringify(body)}))
 return {calls,request}
}
test('verified identity overrides arbitrary client user and actor fields',async()=>{
 const {calls,request}=fixture()
 assert.equal((await request({action:'claim',provider:'vote4us',token:K,confirmed:true,user_id:B,p_user:B})).status,200)
 assert.equal(calls[0].args.p_user,A)
 assert.equal(calls[0].args.p_confirmed,true)
 assert.equal((await request({action:'admin_suspend',target:B,suspended:true,reason:'fixture review',actor:B})).status,200)
 assert.equal(calls[1].args.p_actor,A)
 assert.equal(calls[1].args.p_user,B)
})
test('unverified sessions, anonymous users, bad origins and invalid input never reach RPC',async()=>{
 const {calls,request}=fixture()
 assert.equal((await request({action:'status'},'bad')).status,401)
 assert.equal((await request({action:'status'},'guest')).status,403)
 assert.equal((await request({action:'status'},'valid','https://other.invalid')).status,403)
 assert.equal((await request({action:'claim',provider:'vote4us',token:K,confirmed:false})).status,400)
 assert.equal((await request({action:'start',provider:'webgamecharts'})).status,400)
 assert.equal((await request({action:'admin_suspend',target:B,suspended:true,reason:''})).status,400)
 assert.equal(calls.length,0)
})
test('non-admin cannot read or change participant state',async()=>{
 let called=false
 const handler=makeHandler({authenticate:async()=>({id:B,email_confirmed_at:'now'}),call:async()=>{called=true},adminLookup:async()=>false,readAdmin:async()=>{called=true}})
 for(const action of ['admin_status','admin_suspend']){
  const res=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{authorization:'Bearer valid'},body:JSON.stringify({action,target:A,suspended:true,reason:'test'})}))
  assert.equal(res.status,403)
 }
 assert.equal(called,false)
})
test('backend failure never returns success or exposes internal errors',async()=>{
 const handler=makeHandler({authenticate:async()=>({id:A,email_confirmed_at:'now'}),call:async()=>{throw new Error('internal fixture secret')},adminLookup:async()=>false})
 const res=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{authorization:'Bearer valid'},body:JSON.stringify({action:'status'})}))
 assert.equal(res.status,503)
 assert.deepEqual(await res.json(),{status:'unavailable'})
})

test('reward acknowledgment is authenticated, account scoped and token validated',async()=>{
 const {calls,request}=fixture();
 assert.equal((await request({action:'reward_ack',token:K,user_id:B})).status,200);
 assert.equal(calls[0].args.p_user,A);assert.equal(calls[0].args.p_action,'reward_ack');assert.equal(calls[0].args.p_token,K);
 assert.equal((await request({action:'reward_ack',token:'bad'})).status,400);
 assert.equal(calls.length,1);
});
