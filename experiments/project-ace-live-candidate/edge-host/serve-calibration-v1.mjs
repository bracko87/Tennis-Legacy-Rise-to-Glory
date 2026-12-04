// Versioned overlay for the pinned Ace singles worker. Apply after bundle verification.
// The marker is attached only at the start of a new match; existing checkpoints
// retain their old probability model. The same point-winning draws are preserved.
export function applyServeCalibration(bundle) {
  function replaceOnce(a,b) {
    if (bundle.split(a).length !== 2) throw Error('Unexpected Ace source: '+a.slice(0,100));
    bundle=bundle.replace(a,b);
  }
  replaceOnce(` const ace=first&&special<q.ace,df=!first&&special<q.doubleFault;
 const winner=ace?server:df?receiver:outcome<q.serverWin?server:receiver;`, ` let ace=first&&special<q.ace,df=!first&&special<q.doubleFault;
 const winner=ace?server:df?receiver:outcome<q.serverWin?server:receiver;
 // Additional serve events are generated only on eligible points, using the existing draws.
 // Preserve the point winner at identical input state; new event types affect condition normally.
 if(s.serveCalibration==='serve-realism-v1'){
   const raw=s.players[server].rawServe??s.players[server].serve;
   if(first&&winner===server&&!ace){
     const delta=Math.max(0,Math.min(.25-q.ace,(s.world==='ATP'?.060:.041)+clamp((raw-50)*.0004,-.014,.020)));
     ace=special<Math.min(1,q.ace+delta/Math.max(.001,q.serverWin));
   }else if(!first&&winner===receiver&&!df){
     const delta=Math.max(0,Math.min(.18-q.doubleFault,s.world==='ATP'?.040:.048));
     df=special<Math.min(1,q.doubleFault+delta/Math.max(.001,1-q.serverWin));
   }
 }`);
  replaceOnce('let s=cp.state;','let s=cp.state; s.serveCalibration="serve-realism-v1"; s.world=snapshot.world;');
  replaceOnce('metadata:{weather:f.weather,','metadata:{...(s.serveCalibration?{serve_calibration:s.serveCalibration}:{}),weather:f.weather,');
  return bundle;
}
