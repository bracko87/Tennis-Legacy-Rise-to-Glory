import { createHash, timingSafeEqual } from 'node:crypto'
import { tick } from './engine-bundle.mjs'

const digest = value => createHash('sha256').update(value).digest()
const respond = (status, body) => new Response(JSON.stringify(body), {
  status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
})

// Dependency injection only for isolated tests. No caller-supplied match, RPC name,
// profile, tactic, URL or database credential can enter the worker.
export function createHandler({ env, transport = fetch, advance = tick }) {
  return async request => {
    if (request.method !== 'POST') return respond(405, { status: 'method_not_allowed' })
    const expected = env('ACE_SCHEDULER_TOKEN')
    if (!expected || expected.length < 32 || env('ACE_EDGE_ENABLED') !== 'yes') {
      return respond(503, { status: 'disabled' })
    }
    const supplied = request.headers.get('x-ace-scheduler-token') || ''
    if (supplied.length > 256 || !timingSafeEqual(digest(supplied), digest(expected))) {
      return respond(403, { status: 'forbidden' })
    }
    const url = env('SUPABASE_URL')
    const key = env('SUPABASE_SERVICE_ROLE_KEY')
    const expectedUrl = env('ACE_EXPECTED_PROJECT_URL')
    let base
    try {
      base = new URL(url)
      if (!key || !expectedUrl || base.origin !== new URL(expectedUrl).origin ||
          base.protocol !== 'https:' || base.username || base.password || base.pathname !== '/' ||
          base.search || base.hash) throw Error('Invalid project configuration')
    } catch { return respond(503, { status: 'misconfigured' }) }
    const rpc = async (name, body) => {
      if (!['ace_live_claim_v1', 'ace_live_commit_v1', 'ace_live_settle_v1'].includes(name)) throw Error('Disallowed RPC')
      const response = await transport(new URL('/rest/v1/rpc/' + name, base), {
        method: 'POST',
        headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
        body: JSON.stringify(body), redirect: 'error', signal: AbortSignal.timeout(15000),
      })
      if (!response.ok) throw Error('RPC failed')
      return response.json()
    }
    try {
      const result = await advance(rpc)
      // No checkpoint, match data, internal error messages or secrets in responses.
      return respond(200, { status: result === null ? 'idle' : 'processed' })
    } catch {
      return respond(503, { status: 'retry' })
    }
  }
}
