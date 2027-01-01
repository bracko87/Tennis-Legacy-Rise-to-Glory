const fs=require('fs'),assert=require('assert/strict');
const {Client}=require(process.env.EXPANSION70_PG_MODULE || 'pg');
const dir=__dirname, read=f=>fs.readFileSync(dir+'/'+f,'utf8');
const strip=s=>s.split('\n').filter(l=>!l.startsWith('\\')).join('\n');
// Dedicated disposable local PostgreSQL only. Never point at a shared cluster.
const conn={host:'127.0.0.1',port:55493,user:'postgres'};
const query=async (c,sql)=>c.query(sql);
(async()=>{
 const root=new Client({...conn,database:'postgres'});await root.connect();await root.query('CREATE DATABASE tennis_expansion70_test');await root.end();
 const c=new Client({...conn,database:'tennis_expansion70_test'});await c.connect();
 try{
  await query(c,strip(read('local_fixture.sql')));
  let combined=read('test_combined.sql');
  let setup=strip(combined.slice(0,combined.indexOf('\\ir review_expansion70_core.sql')));
  await query(c,setup+'\nCOMMIT;');
  // The reduced fixture omits full career dependencies. Original review uses this flag.
  await query(c,"SET check_function_bodies=off; CREATE OR REPLACE FUNCTION public.get_game_clock_v1() RETURNS TABLE(game_total_seconds bigint,speed_multiplier int) LANGUAGE sql STABLE AS $$ SELECT 5416955::bigint,2 $$;");
  const release=read('release_expansion70.sql');
  const count=async()=> (await query(c,"SELECT (SELECT count(*)::int FROM public.tournament_series) series,(SELECT count(*)::int FROM public.tournament_editions WHERE season_number=2) season2,(SELECT count(*)::int FROM public.tournament_series WHERE slug LIKE 'expansion70-%') expansion")).rows[0];
  const base={series:597,season2:597,expansion:0};
  assert.deepEqual(await count(),base);
  await query(c,release); assert.deepEqual(await count(),base); console.log('PASS baseline present: rehearsal rolls back all changes');
  // An altered original function must abort before any insert.
  await query(c,"CREATE OR REPLACE FUNCTION control_center_private.verify_tennis_season2_calendar_v1() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT '{}'::jsonb $$");
  try{await query(c,release);assert.fail('drift accepted');}catch(e){if(!/Function drift/.test(e.message))throw e;await query(c,'ROLLBACK');}
  assert.deepEqual(await count(),base);
  const old=read('review_season_compatibility.sql').split('$old$')[1];await query(c,old);
  console.log('PASS function drift rejected without changes');
  await query(c,"CREATE OR REPLACE FUNCTION public.get_game_clock_v1() RETURNS TABLE(game_total_seconds bigint,speed_multiplier int) LANGUAGE sql STABLE AS $$ SELECT 120*86400::bigint,2 $$");
  try{await query(c,release);assert.fail('late release accepted');}catch(e){if(!/Release window closed/.test(e.message))throw e;await query(c,'ROLLBACK');}
  assert.deepEqual(await count(),base);
  await query(c,"CREATE OR REPLACE FUNCTION public.get_game_clock_v1() RETURNS TABLE(game_total_seconds bigint,speed_multiplier int) LANGUAGE sql STABLE AS $$ SELECT 5416955::bigint,2 $$");
  console.log('PASS late release rejected without changes');
  // Production currently has no Season 2 editions.
  await query(c,'DELETE FROM public.tournament_editions WHERE season_number=2');
  const empty={series:597,season2:0,expansion:0};
  await query(c,release); assert.deepEqual(await count(),empty);console.log('PASS empty baseline: rehearsal creates then rolls back Season 2 and expansion');
  // Commit only inside isolated local database, to verify real release persistence.
  await query(c,release.replace(/ROLLBACK;\s*$/,'COMMIT;'));
  assert.deepEqual(await count(),{series:667,season2:667,expansion:70});
  assert.equal((await query(c,"SELECT (control_center_private.verify_tennis_season2_calendar_v1()->>'coverage_verified')::boolean ok")).rows[0].ok,true);
  assert.equal((await query(c,'SELECT control_center_private.prepare_tennis_expansion70_calendar_v1(2) n')).rows[0].n,0);
  console.log('PASS committed local activation: 667 series, 667 S2 editions, 70 expansion, parity and recurrence');
  try{await query(c,release);assert.fail('duplicate install accepted');}catch(e){if(!/Unexpected baseline/.test(e.message))throw e;await query(c,'ROLLBACK');}
  assert.deepEqual(await count(),{series:667,season2:667,expansion:70}); console.log('PASS repeat release rejected without changes');
 }finally{await c.end();}
})().catch(e=>{console.error(e);process.exit(1)});
