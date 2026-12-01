import assert from 'node:assert/strict'
import { createHandler } from './handler.mjs'
import { tick } from './engine-bundle.mjs'
import original from '../worker/live-worker.cjs'
const token = 'isolated-test-token-not-a-real-secret-0123456789'
const values = {
  ACE_SCHEDULER_TOKEN: token, ACE_EDGE_ENABLED: 'yes',
  SUPABASE_URL: 'https://example.invalid/', ACE_EXPECTED_PROJECT_URL: 'https://example.invalid',
  SUPABASE_SERVICE_ROLE_KEY: 'test-only-fake-key',
}
const req = (secret = token, method = 'POST') => new Request('https://example.invalid/worker', {
  method, headers: { 'x-ace-scheduler-token': secret },
})
let calls = []
const transport = async (url, opts) => {
  calls.push({ url: String(url), opts })
  return new Response('null', { status: 200 })
}
const env = k => values[k]
const h = createHandler({ env, transport })
assert.equal((await h(req('wrong'))).status,403)
assert.equal((await h(req('', 'GET'))).status,405)
assert.equal(calls.length,0)
values.ACE_EDGE_ENABLED='no'
assert.equal((await h(req())).status,503)
values.ACE_EDGE_ENABLED='yes'
values.ACE_EXPECTED_PROJECT_URL='https://wrong.invalid'
assert.equal((await h(req())).status,503)
values.ACE_EXPECTED_PROJECT_URL='https://example.invalid'
assert.equal(calls.length,0)
const res=await h(req())
assert.equal(res.status,200)
assert.deepEqual(await res.json(),{status:'idle'})
assert.equal(calls.length,1)
assert.equal(calls[0].url,'https://example.invalid/rest/v1/rpc/ace_live_claim_v1')
assert.equal(calls[0].opts.headers.apikey,'test-only-fake-key')
const a=[],b=[]
assert.equal(await tick(async (n,p)=>{a.push([n,p]);return null}),null)
assert.equal(await original.tick(async (n,p)=>{b.push([n,p]);return null}),null)
assert.deepEqual(a,b)
const fail=createHandler({env,transport:async()=>new Response('private-error',{status:500})})
const error=await fail(req())
assert.equal(error.status,503)
assert.deepEqual(await error.json(),{status:'retry'})
console.log('PASS: hosted worker fails closed, authorizes only the scheduler, pins destination, and makes one bounded worker invocation.')
