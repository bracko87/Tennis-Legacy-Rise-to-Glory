// Build only: deterministic artifact inputs are pinned before bundling.
import assert from 'node:assert/strict';
import {readFileSync,mkdirSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {resolve,dirname} from 'node:path';
import {build} from 'esbuild';
const dir=import.meta.dirname;
const manifest={
 'engine.cjs':'04faa6a59a0d0fd565498fdc8c01241d0088347e',
 'profile.cjs':'89ed6a13dbf962e64651a7f75ac9ed90b27b55ce',
 'balance-review.cjs':'2d488086b4152cce3fab8d9bd6fcf03a956072b3',
 'versioned-doubles-worker.mjs':'ff475a99e56a2480078aac70de4b83c169907baa',
 '../../src/lib/doublesReplay.mjs':'032c1ec1f9daf60a7cce2da993b738088a76c0a0',
 '../../src/lib/doublesCompletedScore.mjs':'f0b8d1b883befc00b7e83b5d2aba0fc0579d79e6',
 'supervised-doubles-worker.mjs':'ec452cfb9a85f257482fc4987cfa62a54abf78fa'
};
const files={};
for(const [name,sha] of Object.entries(manifest)){
 const b=readFileSync(resolve(dir,name));
 assert.equal(createHash('sha1').update('blob '+b.length+'\0').update(b).digest('hex'),sha,'Unreviewed '+name);
 files[name]=b.toString('utf8');
}
const v=files['versioned-doubles-worker.mjs'],w=files['supervised-doubles-worker.mjs'];
const vs=v.indexOf('export async function tickVersionedDoubles('),ws=w.indexOf('export async function cycle('),we=w.indexOf('async function main()',ws);
assert(vs>=0&&ws>=0&&we>ws);
const text=[
 "import baseline from './profile.cjs';",
 "import alternative from './balance-review.cjs';",
 "import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';",
 "const models=Object.freeze({'d02-experimental-1':baseline.simulateProfileDoubles,'d02-balance-review-2-moderated':alternative.simulateModeratedDoubles});",
 w.split('\n').find(x=>x.startsWith('const uuid=')),
 v.slice(vs),w.slice(ws,we)
].join('\n');
const out=resolve(process.argv[2]||'');
if(!process.argv[2]||!out.endsWith('.mjs'))throw Error('Explicit .mjs output required');
const result=await build({stdin:{contents:text,resolveDir:dir,sourcefile:'reviewed-doubles-worker.mjs'},bundle:true,format:'esm',platform:'neutral',target:'es2022',write:false,legalComments:'none'});
assert.equal(result.outputFiles.length,1);mkdirSync(dirname(out),{recursive:true});writeFileSync(out,result.outputFiles[0].contents);
console.log('PASS: seven pinned sources, portable hosted engine bundle built');
