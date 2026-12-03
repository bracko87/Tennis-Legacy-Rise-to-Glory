import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
const guard=readFileSync(new URL('installation-guard.sql',import.meta.url),'utf8');
const rehearsal=readFileSync(new URL('installation-rehearsal.sql',import.meta.url),'utf8');
const expectedFiles=[...rehearsal.matchAll(/^\\ir (.+)$/gm)].map(x=>x[1]);
assert.equal(expectedFiles.length,13);
for(const file of new Set(expectedFiles)) {
 const source=readFileSync(new URL(file,import.meta.url),'utf8');
 assert(!/^\s*(BEGIN;|COMMIT;|ROLLBACK;|\\connect|\\c\s|\\!)/im.test(source),'Unexpected transaction or connection change: '+file);
}
assert.equal((rehearsal.match(/^ROLLBACK;$/gm)||[]).length,1);
assert(!/^COMMIT;/im.test(rehearsal));
function sql(s,db='ace_doubles_rehearsal',bad=null){
 const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1','-d',db],{input:s,encoding:'utf8'});
 if(bad){assert.notEqual(p.status,0);assert.match(p.stderr,bad);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
}
sql(guard,'postgres',/database name required/i);
sql('CREATE DATABASE ace_doubles_rehearsal;','postgres');
sql(guard,undefined,/marker required/i);
sql("CREATE SCHEMA ace_rehearsal_local; CREATE TABLE ace_rehearsal_local.marker(purpose text); INSERT INTO ace_rehearsal_local.marker VALUES('schema-only rollback rehearsal');");
sql(guard,undefined,/schema missing/i);
sql("CREATE SCHEMA auth; CREATE TABLE auth.users(id int); CREATE TABLE public.players(id int); CREATE TABLE public.tournament_matches(id int); CREATE TABLE public.tournament_doubles_matches(id int);");
for(const table of ['auth.users','public.players','public.tournament_matches','public.tournament_doubles_matches']){
 sql('INSERT INTO '+table+' VALUES(1);');
 sql(guard,undefined,/zero users, players and matches/i);
 sql('DELETE FROM '+table+';');
}
sql('CREATE SCHEMA cron; CREATE TABLE cron.job(active boolean); INSERT INTO cron.job VALUES(true);');
sql(guard,undefined,/Disable all local cron jobs/i);
sql('UPDATE cron.job SET active=false;');
sql('CREATE SCHEMA ace_doubles_review_private;');
sql(guard,undefined,/Existing doubles review installation/i);
sql('DROP SCHEMA ace_doubles_review_private;');
sql('BEGIN;\n'+guard+'\nCREATE SCHEMA ace_doubles_review_private; ROLLBACK;');
assert.equal(sql("SELECT to_regnamespace('ace_doubles_review_private') IS NULL;"),'t');
// Failed statement must roll back earlier transactional DDL on disconnect.
sql('BEGIN;\n'+guard+'\nCREATE SCHEMA ace_doubles_review_private; SELECT 1/0; COMMIT;',undefined,/division by zero/i);
assert.equal(sql("SELECT to_regnamespace('ace_doubles_review_private') IS NULL;"),'t');
console.log('N03-O local guard and rollback smoke PASS (not full-schema installation)');
