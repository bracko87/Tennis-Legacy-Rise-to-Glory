import {test} from 'node:test';
import assert from 'node:assert/strict';
import {tennisVoteLocalEnabled as enabled} from '../scripts/tennis-vote-build-guard.mjs';
const local={production:false,requested:'1',url:'http://127.0.0.1:54341',key:'sb_publishable_test'};
test('reward adapter defaults off even on localhost',()=>{assert.equal(enabled({...local,requested:undefined}),false);assert.equal(enabled({production:true}),false)});
test('only explicit local adapter builds',()=>{assert.equal(enabled(local),true);assert.equal(enabled({...local,url:'http://localhost:54341'}),true)});
test('production and remote backends refuse adapter activation',()=>{for(const opts of [{production:true},{url:'https://cwfznmroiqcyhfkfcrow.supabase.co'},{url:'http://localhost.example.com:54341'},{url:''},{key:''},{key:'sb_secret_test'},{url:'http://localhost:54341/path'},{requested:'true'}])assert.throws(()=>enabled({...local,...opts}))});
test('JWT must be anonymous, never service role',()=>{const token=role=>'eyJ.'+Buffer.from(JSON.stringify({role})).toString('base64url')+'.x';assert.equal(enabled({...local,key:token('anon')}),true);assert.throws(()=>enabled({...local,key:token('service_role')}))});
