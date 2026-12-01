import assert from 'node:assert/strict'
import { createTicketHandler } from './ticket-handler.mjs'
const token='a'.repeat(64)
const values={ACE_EDGE_ENABLED:'yes',SUPABASE_URL:'https://example.invalid/',ACE_EXPECTED_PROJECT_URL:'https://example.invalid',SUPABASE_SERVICE_ROLE_KEY:'fake-only'}
const env=k=>values[k]
let calls=[],used=false
const transport=async(url,opts)=>{
  calls.push({url:String(url),body:JSON.parse(opts.body)})
  assert.equal(String(url),'https://example.invalid/rest/v1/rpc/ace_live_hosted_claim_v1')
  assert.equal(opts.headers.apikey,'fake-only')
  const ok=!used&&JSON.parse(opts.body).p_ticket===token
  if(ok)used=true
  return new Response(JSON.stringify(ok?{authorized:true,job:null}:{authorized:false}),{status:200})
}
const h=createTicketHandler({env,transport})
const req=(secret=token,method='POST')=>new Request('https://example.invalid/worker',{method,headers:{'x-ace-tick-ticket':secret}})
assert.equal((await h(req('wrong'))).status,403)
assert.equal((await h(req('', 'GET'))).status,405)
values.ACE_EDGE_ENABLED='no'
assert.equal((await h(req())).status,503)
values.ACE_EDGE_ENABLED='yes'
values.ACE_EXPECTED_PROJECT_URL='https://wrong.invalid'
assert.equal((await h(req())).status,503)
values.ACE_EXPECTED_PROJECT_URL='https://example.invalid'
assert.equal(calls.length,0)
assert.equal((await h(req('b'.repeat(64)))).status,403)
const res=await h(req());assert.equal(res.status,200);assert.deepEqual(await res.json(),{status:'idle'})
assert.equal((await h(req())).status,403)
const bypass=createTicketHandler({env,transport,advance:rpc=>rpc('ace_live_settle_v1',{})})
const count=calls.length
assert.equal((await bypass(req())).status,503);assert.equal(calls.length,count)
const failed=createTicketHandler({env,transport:async()=>new Response('private failure',{status:500})})
const err=await failed(req());assert.equal(err.status,503);assert.deepEqual(await err.json(),{status:'retry'})
console.log('PASS: one authorized hosted claim, replay denied, project pinned, no direct claim or settlement bypass.')
