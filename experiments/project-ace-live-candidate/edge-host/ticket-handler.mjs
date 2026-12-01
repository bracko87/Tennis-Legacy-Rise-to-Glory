import { tick } from './engine-bundle.mjs'

const respond = (status, body) => new Response(JSON.stringify(body), {
  status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
})

export function createTicketHandler({ env, transport = fetch, advance = tick }) {
  return async request => {
    if (request.method !== 'POST') return respond(405, { status: 'method_not_allowed' })
    if (env('ACE_EDGE_ENABLED') !== 'yes') return respond(503, { status: 'disabled' })
    const ticket = request.headers.get('x-ace-tick-ticket') || ''
    if (!/^[0-9a-f]{64}$/.test(ticket)) return respond(403, { status: 'forbidden' })
    const key = env('SUPABASE_SERVICE_ROLE_KEY')
    let base
    try {
      base = new URL(env('SUPABASE_URL'))
      const expected = new URL(env('ACE_EXPECTED_PROJECT_URL'))
      if (!key || base.origin !== expected.origin || base.protocol !== 'https:' ||
          base.username || base.password || base.pathname !== '/' ||
          base.search || base.hash) throw Error('Invalid project configuration')
    } catch { return respond(503, { status: 'misconfigured' }) }
    const call = async (name, body) => {
      const response = await transport(new URL('/rest/v1/rpc/' + name, base), {
        method: 'POST',
        headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
        body: JSON.stringify(body), redirect: 'error', signal: AbortSignal.timeout(15000),
      })
      if (!response.ok) throw Error('RPC failed')
      return response.json()
    }
    const forbidden = Symbol('forbidden')
    let claimed = false, authorized = false
    const rpc = async (name, body) => {
      if (name === 'ace_live_claim_v1') {
        if (claimed) throw Error('Repeated claim')
        claimed = true
        const result = await call('ace_live_hosted_claim_v1', { p_ticket: ticket })
        if (result?.authorized !== true) throw forbidden
        if (!Object.hasOwn(result, 'job')) throw Error('Invalid claim response')
        authorized = true
        return result.job
      }
      if (!authorized || !['ace_live_commit_v1', 'ace_live_settle_v1'].includes(name)) {
        throw Error('Disallowed RPC')
      }
      return call(name, body)
    }
    try {
      const result = await advance(rpc)
      if (!authorized) throw Error('Missing authorized claim')
      return respond(200, { status: result === null ? 'idle' : 'processed' })
    } catch (error) {
      return error === forbidden ? respond(403, { status: 'forbidden' }) : respond(503, { status: 'retry' })
    }
  }
}
