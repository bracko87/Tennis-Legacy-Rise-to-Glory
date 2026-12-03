// Candidate entrypoint template. Package only with generated engine-bundle.mjs and handler.
// Set these environment variables in the approved hosted environment; no credentials here.
import {cycle} from './engine-bundle.mjs';
import {createDoublesTicketHandler} from './hosted-doubles-handler.mjs';
Deno.serve(createDoublesTicketHandler({env:(name)=>Deno.env.get(name),advance:cycle}));
