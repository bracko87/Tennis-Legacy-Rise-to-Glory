import {spawnSync} from 'node:child_process';
import {resolve} from 'node:path';
// Explicit TCP loopback, fixed database, no URI or inherited PG service override.
// Operator must use a dedicated local instance, without outbound access/cron.
if(process.argv.length!==3||!/^\d{4,5}$/.test(process.argv[2]))throw Error('Usage: node rehearse-installation.mjs LOCAL_POSTGRES_PORT');
const port=Number(process.argv[2]);if(port<1024||port>65535)throw Error('Invalid local port');
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>!/^PG/i.test(k)));
if(process.env.PGPASSWORD)env.PGPASSWORD=process.env.PGPASSWORD;
const r=spawnSync('psql',['-X','--no-password','-h','127.0.0.1','-p',String(port),'-U','postgres','-d','ace_doubles_rehearsal','-v','ON_ERROR_STOP=1','-f',resolve(import.meta.dirname,'installation-rehearsal.sql')],{env,stdio:'inherit'});
if(r.error)throw r.error;
process.exitCode=r.status??1;
