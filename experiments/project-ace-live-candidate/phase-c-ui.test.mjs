import assert from 'node:assert/strict';
import {canSubmitCoaching,acceptedCoaching,scoreColumns,visibleAnalysis,authorizedPeople,servingSide} from '../../src/components/tournament/ace-live-ui-state.mjs';
const live={status:'active',coaching_open:true,own_side:0,own_player_id:'player',revision:4};
assert(canSubmitCoaching(live,true));
for(const state of [{status:'settling'},{clock_paused:true},{own_side:null},{own_side:1,own_player_id:null},{revision:-1},{coaching_open:false}])assert(!canSubmitCoaching({...live,...state},true));
assert(!canSubmitCoaching(live,false));
assert(acceptedCoaching({status:'accepted',revision:4,side:0},4,0));
for(const reply of [null,{status:'rejected',revision:4,side:0},{status:'accepted',revision:3,side:0},{status:'accepted',revision:4,side:1}])assert(!acceptedCoaching(reply,4,0));
assert.deepEqual(scoreColumns(2,'settling'),{activeSet:null,setNumbers:[1,2,3]});
assert.deepEqual(scoreColumns(3,'active'),{activeSet:4,setNumbers:[1,2,3,4]});
assert.deepEqual(scoreColumns(5,'active'),{activeSet:null,setNumbers:[1,2,3,4,5]});
const data={status:'active',visible_points:8,stats:[{},{}],players:[{visibility:'own',skills:{}},{visibility:'scouted',skills:{}}]};
assert.equal(visibleAnalysis(data,7),null);
assert.equal(visibleAnalysis({...data,status:'complete'},8),null);
assert.equal(visibleAnalysis(data,8),data);
assert.equal(authorizedPeople(data,null),null);
assert.equal(authorizedPeople(data,1),null);
assert.equal(authorizedPeople(data,0),data.players);
assert.equal(authorizedPeople({...data,players:[data.players[0],data.players[0]]},0),null);

const serverView = (server, points, tiebreak, gameEnded) => ({
  status:'active',total_points:gameEnded?20:19,visible_total_points:20,
  last_point:{number:20,server,points,tiebreak}
});
assert.equal(servingSide(serverView(0,[2,1],false,false),true),0);
assert.equal(servingSide(serverView(1,[2,1],false,false),true),1);
assert.equal(servingSide(serverView(0,[4,2],false,true),true),1);
assert.equal(servingSide(serverView(1,[2,4],false,true),true),0);
for (const first of [0,1]) {
  const tieServer = n => n===1?first:Math.floor((n-2)/2)%2===0?1-first:first;
  for(let n=1;n<=30;n++) {
    assert.equal(servingSide(serverView(tieServer(n),[Math.ceil(n/2),Math.floor(n/2)],true,false),true),tieServer(n+1));
    assert.equal(servingSide(serverView(tieServer(n),[Math.ceil(n/2),Math.floor(n/2)],true,true),true),1-first);
  }
}
assert.equal(servingSide({...serverView(0,[2,1],false,false),status:'settling'},true),null);
assert.equal(servingSide(serverView(0,[2,1],false,false),false),null);
assert.equal(servingSide({...serverView(0,[2,1],false,false),last_point:null},true),null);
assert.equal(servingSide({...serverView(0,[2,1],false,false),visible_total_points:21},true),null);

console.log(JSON.stringify({status:'PASS',coaching_owner_connection_revision_gate:true,server_ack_required:true,score_columns_bounded:true,analysis_no_future_leak:true,private_role_alignment:true}));
