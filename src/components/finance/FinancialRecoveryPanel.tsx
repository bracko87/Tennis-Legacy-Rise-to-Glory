import { useEffect, useState } from 'react'
import { Link } from 'react-router'
import { useTranslation } from 'react-i18next'
import { supabase } from '../../lib/supabase'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { useAuth } from '../../auth/AuthContext'

type Loan = { number: number; status: 'active' | 'repaid' | 'liquidated'; remaining: number; installments_paid: number }
type Status = { enabled:boolean; balance:number; loans_used:number; loans_remaining:number; loan_debt:number; residual_debt:number; pending_salary:number; pending_rent:number; pending_obligations?:number; bankruptcy_day:number|null; renting:boolean; monthly_rent:number; loans:Loan[] }

export function useFinancialRecovery() {
 const { user }=useAuth()
 const [data,setData]=useState<Status|null>(null)
 const [failed,setFailed]=useState(false)
 const [loading,setLoading]=useState(true)
 useEffect(()=>{
   let active=true
   setData(null);setFailed(false);setLoading(true)
   async function load(){
     if (!user?.id) { if(active)setLoading(false); return }
     const {data:result,error}=await supabase.rpc('get_my_financial_recovery_v1')
     if (!active)return
     if(error){setFailed(true);setData(null)}else{setFailed(false);setData(result as Status|null)}
     setLoading(false)
   }
   void load()
   const timer=window.setInterval(()=>void load(),30000)
   return()=>{active=false;window.clearInterval(timer)}
 },[user?.id])
 return {data,failed,loading}
}

export function FinancialRecoveryPanel({housingOnly=false}:{housingOnly?:boolean}) {
 const {data}=useFinancialRecovery()
 const {t}=useTranslation()
 const {formatCurrency}=useLocalization()
 if(!data?.enabled || (housingOnly&&!data.renting))return null
 const money=(n:number)=>formatCurrency(n,'USD')
 const status=data.bankruptcy_day!==null?'bankrupt':data.balance<2500||(data.pending_salary>0||data.pending_rent>0||(data.pending_obligations??0)>0)?'atRisk':'healthy'
 return <section className="tlg-finance-v2-panel" aria-label={t('financialRecovery.title')}>
  <div className="tlg-finance-v2-panel-head"><div><h2>{t('financialRecovery.title')}</h2><p>{t('financialRecovery.'+status)}</p></div></div>
  {housingOnly ? <p>{t('financialRecovery.renting')} · {t('financialRecovery.monthlyRent')}: {money(data.monthly_rent)}</p> : <>
   <dl className="tlg-recovery-metrics">
   {([['balance',money(data.balance)],['loansRemaining',data.loans_remaining+' / 3'],['loanDebt',money(data.loan_debt)],['residualDebt',money(data.residual_debt)],['pendingSalary',money(data.pending_salary)],['pendingRent',money(data.pending_rent)],['pendingObligations',money(data.pending_obligations??0)],['monthlyRent',money(data.monthly_rent)]] as const).map(([key,value])=><div key={key}><dt>{t('financialRecovery.'+key)}</dt><dd>{value}</dd></div>)}
   </dl>
   <p>{t(data.renting?'financialRecovery.renting':'financialRecovery.owned')}</p>
   {data.loans.map(l=><div key={l.number}>{t('financialRecovery.loan')} {l.number} · {t('financialRecovery.status'+({active:'Active',repaid:'Repaid',liquidated:'Liquidated'}[l.status]))} · {t('financialRecovery.installments')}: {l.installments_paid}/5 · {money(l.remaining)}</div>)}
  </>}
  <Link to="/game/finance">{t('financialRecovery.openFinance')}</Link>
 </section>
}

export function FinancialRecoveryBanner() {
 const {data}=useFinancialRecovery(); const {t}=useTranslation()
 if(!data?.enabled || !(data.balance<2500||data.pending_salary>0||data.pending_rent>0||(data.pending_obligations??0)>0||data.residual_debt>0||data.loans_used===3&&data.loan_debt>0))return null
 return <aside role="status" className="tlg-recovery-banner">{t(data.bankruptcy_day!==null?'financialRecovery.bankrupt':'financialRecovery.atRisk')} · <Link to="/game/finance">{t('financialRecovery.openFinance')}</Link></aside>
}
