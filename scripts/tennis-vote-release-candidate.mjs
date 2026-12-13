import {readFileSync,writeFileSync} from 'node:fs';
const paths=[
  "docs/tennis-vote-engine-review.sql",
  "docs/tennis-vote-premium-review.sql",
  "docs/tennis-vote-premium-access-review.sql",
  "docs/tennis-vote-notifications-review.sql",
  "docs/tennis-vote-premium-direct-access-review.sql",
  "docs/tennis-vote-membership-coverage-review.sql",
  "docs/tennis-vote-premium-reconciliation-review.sql",
  "docs/tennis-vote-trial-coverage-review.sql",
  "docs/tennis-vote-verified-receipts-review.sql"
];
const root=new URL('../',import.meta.url);
const read=path=>readFileSync(new URL(path,root),'utf8');
const pre="-- TVC-007 GENERATED release candidate; NOT installed, NOT an automatic migration.\n-- Apply atomically to a disposable database first. Live activation is a separate decision.\n-- Regenerate with node scripts/tennis-vote-release-candidate.mjs --write.\nDO $preflight$\nBEGIN\n IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.has_active_premium_v1()')) IS DISTINCT FROM '96ce8479fdb929d54509fa4d775bfe26' THEN\n  RAISE EXCEPTION 'TVC source drift: has_active_premium_v1()';\n END IF;\n IF NOT EXISTS (SELECT 1 FROM control_center_private.tennis_premium_launch_control_v1 WHERE id AND unpaused_at IS NOT NULL) THEN\n  RAISE EXCEPTION 'TVC requires the original welcome-trial launch gate to be open';\n END IF;\n IF to_regnamespace('tennis_vote_private') IS NOT NULL OR to_regclass('public.tennis_vote_rollout_v1') IS NOT NULL THEN\n  RAISE EXCEPTION 'TVC candidate already installed or partial installation detected';\n END IF;\nEND\n$preflight$;";
const post="-- Fail closed: verify initial installed state before the enclosing transaction commits.\nDO $postflight$\nBEGIN\n IF (SELECT count(*) FROM public.tennis_vote_rollout_v1 WHERE id AND NOT enabled)<>1\n OR (SELECT count(*) FROM public.tennis_vote_providers_v1 WHERE required)<>6\n OR EXISTS(SELECT 1 FROM public.tennis_vote_providers_v1 WHERE enabled OR verification_ready)\n OR EXISTS(SELECT 1 FROM public.tennis_vote_accounts_v1)\n THEN RAISE EXCEPTION 'TVC initial rollout not safely disabled'; END IF;\n IF has_function_privilege('authenticated','public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)','EXECUTE')\n OR has_function_privilege('anon','public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)','EXECUTE')\n OR has_function_privilege('authenticated','public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text)','EXECUTE')\n OR has_function_privilege('authenticated','public.tennis_vote_maintenance_v1(integer)','EXECUTE')\n OR has_function_privilege('authenticated','public.tennis_vote_record_verified_v1(text,uuid,timestamptz,text)','EXECUTE')\n OR has_table_privilege('authenticated','tennis_vote_private.verified_receipts_v1','INSERT')\n OR has_table_privilege('authenticated','public.tennis_vote_premium_awards_v1','INSERT')\n OR NOT has_table_privilege('authenticated','public.tennis_vote_premium_awards_v1','SELECT')\n OR NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.tennis_vote_premium_awards_v1'::regclass AND relrowsecurity)\n THEN RAISE EXCEPTION 'TVC permission contract failed'; END IF;\nEND\n$postflight$;";
const result=[pre,...paths.map(path=>'-- BEGIN '+path+'\n'+read(path).trim()+'\n-- END '+path),post].join('\n\n')+'\n';
const output=new URL('docs/tennis-vote-release-candidate.sql',root);
if(process.argv.includes('--write'))writeFileSync(output,result);
else if(readFileSync(output,'utf8')!==result)throw Error('Release candidate out of sync: regenerate explicitly');
console.log('TVC release candidate '+(process.argv.includes('--write')?'generated':'verified'));
