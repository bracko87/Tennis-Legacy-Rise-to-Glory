import { useEffect,useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router'
import { useAuth } from '../../auth/AuthContext'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { localizeNotification } from '../../i18n/notificationLocalization'
import { supabase } from '../../lib/supabase'
type Message={id:string; notification_code:string; title:string;message:string;payload:Record<string,unknown>;created_at:string;read_at:string|null;route:string|null}
export function FinancialRecoveryInbox() {
 const {user}=useAuth();const {t}=useTranslation();const {formatRealDate}=useLocalization()
 const [items,setItems]=useState<Message[]>([]);const [loading,setLoading]=useState(true);const [failed,setFailed]=useState(false)
 useEffect(()=>{
  let alive=true;setItems([]);setLoading(true)
  async function load(){
    if(!user?.id){if(alive)setLoading(false);return}
    const {data,error}=await supabase.from('user_notifications').select('id,notification_code,title,message,payload,created_at,read_at,route').eq('user_id',user.id).like('notification_code','finance.recovery.%').is('archived_at',null).order('created_at',{ascending:false}).limit(100)
    if(!alive)return
    if(error){setFailed(true);setLoading(false);return}
    setFailed(false);setItems((data??[]) as Message[]);setLoading(false)
    const unread=(data??[]).filter(row=>!row.read_at).map(row=>row.id)
    if(unread.length){const {error:e}=await supabase.from('user_notifications').update({read_at:new Date().toISOString()}).eq('user_id',user.id).in('id',unread).is('read_at',null);if(e&&alive)setFailed(true)}
  }
  void load();const timer=window.setInterval(()=>void load(),10000)
  return()=>{alive=false;window.clearInterval(timer)}
 },[user?.id])
 if(loading)return <p>{t('financialRecovery.loading')}</p>
 if(failed)return <p role="alert">{t('financialRecovery.error')}</p>
 if(!items.length)return <p>{t('financialRecovery.noMessages')}</p>
 return <>{items.map(item=>{const local=localizeNotification(item,t);return <article key={item.id} className="tlg-support-message"><strong>{local.title}</strong><small>{formatRealDate(item.created_at,{dateStyle:'short',timeStyle:'short'})}</small><p>{local.message}</p><Link to="/game/finance">{t('financialRecovery.openFinance')}</Link></article>})}</>
}
