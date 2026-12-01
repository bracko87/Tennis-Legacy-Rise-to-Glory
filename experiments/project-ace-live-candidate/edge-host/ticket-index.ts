/// <reference lib="deno.ns" />
import { createTicketHandler } from './ticket-handler.mjs'
Deno.serve(createTicketHandler({
  env: (name: string) => name === 'ACE_EDGE_ENABLED' ? 'yes'
    : name === 'ACE_EXPECTED_PROJECT_URL' ? 'https://cwfznmroiqcyhfkfcrow.supabase.co'
    : Deno.env.get(name),
}))
