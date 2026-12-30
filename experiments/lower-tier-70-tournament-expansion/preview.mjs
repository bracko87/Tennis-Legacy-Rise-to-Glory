import http from 'node:http';
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import assert from 'node:assert/strict';
import {seasonEvents,timeline} from './preview-model.mjs';
const dir=path.dirname(fileURLToPath(import.meta.url));
const root=path.resolve(dir,'../..');
const files=new Map([['/', ['preview.html','text/html']],['/preview.css',['preview.css','text/css']],['/preview-client.mjs',['preview-client.mjs','text/javascript']],['/preview-model.mjs',['preview-model.mjs','text/javascript']],['/candidates_v2.json',['candidates_v2.json','application/json']],['/preview-data.json',['preview-data.json','application/json']]]);
for(const name of ['module-tabs-calendar.css','tournament-calendar.css','tournament-status.css','tournament-detail.css','tournament-detail-v2.css']) files.set('/styles/'+name,[path.join(root,'src/styles',name),'text/css']);
const asset=new Map();
for(const [url,[file,type]] of files) asset.set(url,{type,body:await fs.readFile(path.resolve(dir,file))});
const manifest=JSON.parse(asset.get('/candidates_v2.json').body), snapshot=JSON.parse(asset.get('/preview-data.json').body);
function test(){
  assert.equal(manifest.tournaments.length,70);
  assert.equal(new Set(manifest.tournaments.map(x=>x.slug)).size,70);
  for(const s of [1,2]){
    const events=seasonEvents(manifest,s);
    assert.equal(events.length,s===1?35:70);
    for(const world of ['ATP','WTA']) for(const t of events){
      const c=snapshot.tiers[t.category_code],d=timeline(t,s,world,manifest,snapshot);
      assert.equal(c.payouts.length,8);assert.equal(c.draw,32);
      assert(d.open<d.close&&d.close<=d.lateOpen&&d.lateOpen<d.lateClose&&d.lateClose<d.draw&&d.draw<d.start);
    }
  }
  assert(!asset.has('/api')&&!asset.has('/.env'));
  console.log('PASS: 70 unique tournaments, 35/70 seasons, both worlds, 210 registration timelines, 3 tier templates, all local assets.');
}
test();
if(process.argv.includes('--test')) process.exit(0);
const port=5187;
const server=http.createServer((req,res)=>{
  res.setHeader('Content-Security-Policy',"default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'");
  res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff');
  if(!['GET','HEAD'].includes(req.method)){res.writeHead(405);res.end('Read-only preview');return;}
  if(!['127.0.0.1:'+port,'localhost:'+port].includes(req.headers.host)){res.writeHead(403);res.end('Local only');return;}
  const f=asset.get(req.url);
  if(!f){res.writeHead(404);res.end('Not found');return;}
  res.writeHead(200,{'Content-Type':f.type+'; charset=utf-8'});res.end(req.method==='HEAD'?undefined:f.body);
});
server.on('error',err=>{console.error('Preview could not start: '+err.message);process.exitCode=1});
server.listen(port,'127.0.0.1',()=>console.log('Tennis Legacy private preview: http://127.0.0.1:'+port+'  |  Ctrl+C stops it.'));
