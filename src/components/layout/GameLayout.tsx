import type { ReactNode } from 'react'
import { useEffect, useState } from 'react'
import { useAuth } from '../../auth/AuthContext'

import '../../styles/dashboard-v3.css'
import '../../styles/dashboard-v4.css'
import '../../styles/dashboard-v5.css'
import '../../styles/dashboard-v6.css'
import '../../styles/commerce.css'
import '../../styles/cpx-rewards.css'
import { getReferralBrowserHash } from '../../lib/referrals'
import { lockBodyScroll } from '../../lib/bodyScrollLock'
import { readSidebarCollapsed, saveSidebarCollapsed } from '../../lib/sidebarPreference'
import { supabase } from '../../lib/supabase'
import EarnCoinsDialog from '../rewards/EarnCoinsDialog'
import GameFooter from './GameFooter'
import GameHeader from './GameHeader'
import GameSidebar from './GameSidebar'
import GuestExpiryNotice from '../guest/GuestExpiryNotice'
import ConvertedGuestProfileReminder from '../guest/ConvertedGuestProfileReminder'
import '../../styles/guest-conversion.css'

export interface GameLayoutProps {
  title: string
  subtitle?: string
  children: ReactNode
}

export default function GameLayout({ title, subtitle, children }: GameLayoutProps) {
  const [sidebarCollapsed, setSidebarCollapsed] = useState(readSidebarCollapsed)
  const [sidebarMobileOpen, setSidebarMobileOpen] = useState(false)
  const [earnCoinsOpen, setEarnCoinsOpen] = useState(false)

  useEffect(() => {
    saveSidebarCollapsed(sidebarCollapsed)
  }, [sidebarCollapsed])

  useEffect(() => {
    if (!sidebarMobileOpen) return

    const releaseScrollLock = lockBodyScroll()
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setSidebarMobileOpen(false)
    }
    const onResize = () => {
      if (window.innerWidth > 980) setSidebarMobileOpen(false)
    }

    window.addEventListener('keydown', onKeyDown)
    window.addEventListener('resize', onResize)
    return () => {
      window.removeEventListener('keydown', onKeyDown)
      window.removeEventListener('resize', onResize)
      releaseScrollLock()
    }
  }, [sidebarMobileOpen])

  useEffect(() => {
    const openCoins = () => setEarnCoinsOpen(true)
    window.addEventListener('tlg:open-earn-coins', openCoins)
    return () => window.removeEventListener('tlg:open-earn-coins', openCoins)
  }, [])

  useEffect(() => {
    let active = true

    async function recordReferralActivity() {
      try {
        const browserHash = await getReferralBrowserHash()
        if (!active) return
        await supabase.rpc('record_referral_activity_v1', { p_browser_hash: browserHash })
      } catch {
        // Referral activity must never interrupt normal gameplay.
      }
    }

    void recordReferralActivity()
    return () => { active = false }
  }, [])

  return (
    <div className="tlg-v2-shell">
      <GameSidebar
        isCollapsed={sidebarCollapsed}
        onToggleCollapse={() => setSidebarCollapsed((value) => !value)}
        isMobileOpen={sidebarMobileOpen}
        onMobileClose={() => setSidebarMobileOpen(false)}
      />

      <div className="tlg-v2-workspace">
        <GameHeader
          title={title}
          subtitle={subtitle}
          onToggleSidebarMobile={() => setSidebarMobileOpen((value) => !value)}
          mobileNavigationOpen={sidebarMobileOpen}
        />

        <main
          className="tlg-v2-content"
          data-tutorial-page-content
          data-tutorial-page-title={title}
        >
          {children}
        </main>

        <GameFooter />
        <EarnCoinsDialog open={earnCoinsOpen} onClose={() => setEarnCoinsOpen(false)} />
        <WinterCampaign />
        <GuestExpiryNotice />
        <ConvertedGuestProfileReminder />
      </div>
    </div>
  )
}

declare const __TL_VOTE_PREVIEW__: boolean
const winterImage = 'https://okuravitxocyevkexfgi.supabase.co/storage/v1/object/public/Admin%20Staff/Others/Tennis%20Legacy%20main%20promotion.png'
const winterClaims = new Map<string, Promise<any>>()
function WinterCampaign() {
  const { user } = useAuth()
  const preview = typeof __TL_VOTE_PREVIEW__ !== 'undefined' && __TL_VOTE_PREVIEW__ && ['localhost','127.0.0.1'].includes(window.location.hostname) && new URLSearchParams(window.location.search).get('winterPreview') === '1'
  const [active, setActive] = useState(false)
  const [popup, setPopup] = useState(false)
  const userId = user?.id
  useEffect(() => {
    if (!userId) return
    let alive = true
    let busy = false
    const key = 'winter-preview-2026:' + userId
    async function refresh() {
      if (busy) return
      busy = true
      try {
        if (preview) {
          if (!alive) return
          setActive(true)
          if (!sessionStorage.getItem(key)) { sessionStorage.setItem(key,'1'); setPopup(true) }
          return
        }
        const { data, error } = await supabase.rpc('get_winter_promotion_v1', { p_claim_popup: false })
        if (!alive) return
        const enabled = !error && data?.active === true
        setActive(enabled)
        if (!enabled) { setPopup(false); return }
        let claim = winterClaims.get(userId!)
        if (!claim) {
          claim = Promise.resolve(supabase.rpc('get_winter_promotion_v1', { p_claim_popup: true }))
          winterClaims.set(userId!, claim)
        }
        const result = await claim
        if (result.error) { winterClaims.delete(userId!); return }
        if (alive && result.data?.show_popup === true && winterClaims.get(userId!) === claim) {
          winterClaims.set(userId!, Promise.resolve({data:{show_popup:false}}))
          setPopup(true)
        }
      } catch { winterClaims.delete(userId!) } finally { busy = false }
    }
    void refresh()
    const timer = window.setInterval(refresh, 60000)
    return () => { alive = false; window.clearInterval(timer) }
  }, [userId, preview])
  if (!active || !userId) return null
  const href = '/game/pro-packages' + (preview ? '?winterPreview=1' : '')
  return <>
    <a href={href} aria-label="Christmas and New Year offers" title="Christmas and New Year offers" style={{position:'fixed',right:12,top:'42%',zIndex:100,background:'#124b78',color:'white',padding:'12px',borderRadius:12,boxShadow:'0 4px 16px #0004',fontSize:26,textDecoration:'none'}}>🎁</a>
    {popup && <div role="dialog" aria-modal="true" aria-label="Christmas and New Year offers" style={{position:'fixed',inset:0,zIndex:10000,background:'#0009',display:'flex',alignItems:'center',justifyContent:'center',padding:16}} onKeyDown={e=>{if(e.key==='Escape')setPopup(false)}}>
      <div style={{background:'white',borderRadius:14,padding:16,width:'min(900px, 95vw)',maxHeight:'90vh',overflow:'auto',textAlign:'center',color:'#123'}}>
        <button autoFocus onClick={()=>setPopup(false)} aria-label="Close promotion" style={{display:'block',marginLeft:'auto',fontSize:24}}>×</button>
        <img src={winterImage} alt="Christmas and New Year offers: up to 30% off Premium, 20% off coins, free association activation" style={{width:'100%',display:'block'}} />
        {preview && <p>LOCAL PREVIEW — payments disabled</p>}
        <a href={href} style={{display:'inline-block',background:'#12558a',color:'white',padding:'12px 24px',borderRadius:8,marginTop:12}}>View offers</a>
      </div>
    </div>}
  </>
}
