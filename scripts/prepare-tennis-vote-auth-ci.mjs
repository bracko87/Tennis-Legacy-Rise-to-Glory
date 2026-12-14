// CI-only disposable Supabase Auth + full TVC SQL candidate. Never link to a hosted project.
import fs from 'node:fs';
import path from 'node:path';
if(process.env.GITHUB_ACTIONS!=='true')throw Error('CI only');
const target='.tennis-vote-auth-sandbox';
if(fs.existsSync(target))throw Error('Existing sandbox');
const read=p=>fs.readFileSync(p,'utf8');
const slice=(s,a,b)=>{const start=s.indexOf(a),end=s.indexOf(b,start);if(start<0||end<=start)throw Error('Fixture anchor drift');return s.slice(start,end)};
const base=slice(read('tests/tennis-vote-fixture.sql'),'create table public.players','insert into auth.users');
const premium=slice(read('tests/tennis-vote-premium-fixture.sql'),'create schema control_center_private','insert into public.premium_memberships');
const notices=slice(read('tests/tennis-vote-notifications-fixture.sql'),'create table public.app_admins','insert into public.app_admins');
const original=slice(read('tests/tennis-vote-premium-direct-smoke.sql'),'alter table public.billing_transactions add column created_at','-- Apply the exact generated release candidate');
const extra=`
create table public.tennis_vote_ci_marker(id boolean primary key check(id));
insert into public.tennis_vote_ci_marker values(true);
alter table public.players add column first_name text default 'Test',add column last_name text default 'Player',add column image_path text,add column preferred_surface text,add column playing_style text,add column playing_hand text;
alter table public.premium_memberships add column cancel_at_period_end boolean default false,add column monthly_price_eur_cents integer default 0,add column billing_plan_code text,add column billing_period_months integer,add column billing_amount_eur_cents integer,add column coins_per_payment integer,add column stripe_price_id text;
alter table public.players enable row level security;
alter table public.user_wallets enable row level security;
alter table public.premium_memberships enable row level security;
alter table public.app_admins enable row level security;
revoke all on public.players,public.user_wallets,public.premium_memberships,public.app_admins from public,anon,authenticated;
grant select on public.players,public.user_wallets,public.premium_memberships to authenticated;
create policy ci_own_player on public.players for select to authenticated using(owner_user_id=auth.uid());
create policy ci_own_wallet on public.user_wallets for select to authenticated using(user_id=auth.uid());
create policy ci_own_membership on public.premium_memberships for select to authenticated using(user_id=auth.uid());
create function public.is_app_admin_v1() returns boolean language sql stable security definer set search_path='' as $admin$ select exists(select 1 from public.app_admins where user_id=auth.uid() and role='admin' and is_active) $admin$;
revoke all on function public.is_app_admin_v1() from public,anon;
grant execute on function public.is_app_admin_v1() to authenticated;
`;
const config=['project_id = "tennis_vote_auth_sandbox"','[api]','enabled = true','port = 54341','[db]','port = 54342','shadow_port = 54340','major_version = 17','[studio]','enabled = false','[local_smtp]','enabled = true','port = 54344','[auth]','enabled = true','enable_anonymous_sign_ins = true','site_url = "http://127.0.0.1:8002"','[auth.email]','enable_confirmations = true','[db.seed]','enabled = false','[functions.tennis-vote-postback]','verify_jwt = false'].join('\n')+'\n';
const dir=path.join(target,'supabase','migrations');fs.mkdirSync(dir,{recursive:true});
fs.writeFileSync(path.join(target,'supabase','config.toml'),config);
fs.writeFileSync(path.join(dir,'20261213000000_fixture.sql'),[base,premium,notices,original,extra].join('\n'));
fs.writeFileSync(path.join(dir,'20261213000001_vote.sql'),read('docs/tennis-vote-release-candidate.sql'));
for(const slug of ['tennis-vote-claim','tennis-vote-postback']){
 const functionDir=path.join(target,'supabase','functions',slug);
 fs.mkdirSync(functionDir,{recursive:true});
 for(const name of ['index.ts','handler.mjs'])fs.copyFileSync(path.join('supabase','functions',slug,name),path.join(functionDir,name));
}
fs.writeFileSync(path.join(target,'supabase','.env.tvc-local'),'TENNIS_VOTE_ALLOW_LOCAL=true\nTENNIS_VOTE_ARENA_SECRET=fixture-only-arena-ci-secret-not-live\nTENNIS_VOTE_RADAR_SECRET=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n');
console.log('Prepared isolated actual Auth, candidate SQL fixture and exact Edge Function source');
