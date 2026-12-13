-- Synthetic schema, never run against a hosted or production database.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,is_anonymous boolean,deleted_at timestamptz);
create table public.players(id uuid primary key default gen_random_uuid(),owner_user_id uuid,player_type text);
create table public.user_wallets(user_id uuid primary key references auth.users(id) on delete cascade,coins_balance bigint not null default 0 check(coins_balance>=0),lifetime_coins_earned bigint not null default 0 check(lifetime_coins_earned>=0),lifetime_coins_spent bigint not null default 0 check(lifetime_coins_spent>=0),updated_at timestamptz not null default now(),created_at timestamptz not null default now());
create table public.coin_ledger(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id) on delete cascade,amount integer not null check(amount<>0),balance_after bigint not null check(balance_after>=0),entry_type text not null check(entry_type in ('premium_reward','coin_purchase','spend','admin_adjustment','signup_reward','refund','promo','referral_reward','birthday_reward')),description text,reference_id text,created_at timestamptz not null default now());
grant usage on schema auth to service_role;
grant select on public.players to service_role;
grant select,insert,update on public.user_wallets to service_role;
grant select,insert on public.coin_ledger to service_role;
insert into auth.users(id,email,email_confirmed_at,is_anonymous) values
 ('00000000-0000-4000-8000-000000000001','weekly@example.invalid',now(),false),
 ('00000000-0000-4000-8000-000000000002','monthly@example.invalid',now(),false),
 ('00000000-0000-4000-8000-000000000003','guest@example.invalid',now(),true),
 ('00000000-0000-4000-8000-000000000004','reset@example.invalid',now(),false),
 ('00000000-0000-4000-8000-000000000005','day2@example.invalid',now(),false),
 ('00000000-0000-4000-8000-000000000006','day4@example.invalid',now(),false);
insert into public.players(owner_user_id,player_type) select id,'human' from auth.users;
