import { useState,useRef } from 'react'
import { useAuth } from '../../auth/AuthContext'
import { supabase } from '../../lib/supabase'
import { tennisVoteLiveEnabled } from '../layout/TennisVotePreview'

export default function TennisVoteAdminPanel(){
 const {user,isAdmin}=useAuth()
 if(!tennisVoteLiveEnabled||!isAdmin||!user?.id)return null
 return <Panel key={user.id} accountId={user.id}/>
}
function Panel({accountId}:{accountId:string}){
 const [target,setTarget]=useState('')
 const [reason,setReason]=useState('')
 const [record,setRecord]=useState<any>(null)
 const [message,setMessage]=useState('')
 const [busy,setBusy]=useState(false)
 const lock=useRef(false)
 const valid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(target.trim())
 async function request(body:Record<string,unknown>){
   const {data:session}=await supabase.auth.getSession()
   if(session.session?.user.id!==accountId)throw new Error('Session changed')
   const {data,error}=await supabase.functions.invoke('tennis-vote-claim',{body,headers:{Authorization:'Bearer '+session.session.access_token}})
   if(error||data?.status!=='ok')throw new Error('Request unsuccessful')
   return data
 }
 async function run(change?:boolean){
   if(lock.current||!valid)return
   if(change!==undefined&&(!record||record.user_id!==target.trim()||reason.trim().length<3))return
   lock.current=true;setBusy(true);setMessage('')
   try{
    if(change!==undefined){
      if(!window.confirm((change?'Suspend':'Restore')+' this participant? Earned rewards are preserved.'))return
      await request({action:'admin_suspend',target:target.trim(),suspended:change,reason:reason.trim()})
      setReason('')
    }
    const result=await request({action:'admin_status',target:target.trim()})
    setRecord(result.account);setMessage(result.account?'Account loaded.':'No enrolled participant found.')
   }catch{setRecord(null);setMessage('Request failed. Verify authorization and retry.')}
   finally{lock.current=false;setBusy(false)}
 }
 return <section className="tlg-vote-card">
   <h3>Voting Challenge administration</h3>
   <p>Inspect a participant by account UUID. Suspension does not revoke secured rewards.</p>
   <label>Account UUID <input value={target} disabled={busy} onChange={e=>{setTarget(e.target.value);setRecord(null);setMessage('')}} /></label>
   <button type="button" disabled={!valid||busy} onClick={()=>void run()}>Load account</button>
   {record&&<div><p>{record.suspended?'Suspended':'Active'} · {record.streak} / 30 days · {record.pending_coins} pending Coins</p>
   <label>Reason <textarea value={reason} maxLength={1000} disabled={busy} onChange={e=>setReason(e.target.value)}/></label>
   <button type="button" disabled={busy||reason.trim().length<3} onClick={()=>void run(!record.suspended)}>{record.suspended?'Restore':'Suspend'} participation</button></div>}
   <p role="status">{message}</p>
 </section>
}
