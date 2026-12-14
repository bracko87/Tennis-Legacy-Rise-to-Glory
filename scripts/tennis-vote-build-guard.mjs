// Real adapter is opt-in ONLY on an explicitly configured isolated local backend.
export function tennisVoteLocalEnabled({production,requested,url,key}) {
 if (!requested) return false;
 if (requested!=='1' || production || !url || !key) throw Error('Voting reward testing requires an explicit local non-production backend');
 const u=new URL(url);
 if (u.protocol!=='http:' || !['127.0.0.1','localhost','[::1]'].includes(u.hostname) || !u.port || u.username || u.password || u.search || u.hash || u.pathname!=='/') throw Error('Voting reward testing refuses any non-loopback backend');
 if (key.startsWith('eyJ')) {
  let payload;try{payload=JSON.parse(Buffer.from(key.split('.')[1],'base64url').toString('utf8'))}catch{throw Error('Invalid local anonymous key')}
  if(payload.role!=='anon')throw Error('Only local anonymous keys may enter a browser build');
 } else if(!key.startsWith('sb_publishable_'))throw Error('Only local publishable keys may enter a browser build');
 return true;
}

// The installed production adapter ships with every normal production build.
// The database independently controls enrollment, confirmations and payouts.
// Explicit 0 is an emergency UI-only opt-out. Local simulation stays isolated.
export function tennisVoteReleaseEnabled({production,requested,localRequested,url,key}) {
 if (requested==='0') return false;
 if (!production&&!requested) return false;
 if ((requested&&requested!=='1')||!production||localRequested||url!=='https://cwfznmroiqcyhfkfcrow.supabase.co'||typeof key!=='string'||!/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) {
  throw Error('Tennis vote release requires the locked public production backend');
 }
 return true;
}
