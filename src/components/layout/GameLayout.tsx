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
    <style>{`
      @keyframes tlWinterNudge { 0%, 94%, 100% { transform: translateY(0) scale(1); } 96% { transform: translateY(-4px) scale(1.05); } 98% { transform: translateY(0) scale(1.02); } }
      .tl-winter-dialog-grid { display:grid; grid-template-columns:minmax(0, 1.15fr) minmax(0, 1fr); gap:16px 24px; align-items:start; }
      @media (max-width: 760px) { .tl-winter-dialog-grid { grid-template-columns:1fr; gap:16px; } }
      .tl-winter-shortcut { animation: tlWinterNudge 30s ease-in-out infinite; }
      @media (prefers-reduced-motion: reduce) { .tl-winter-shortcut { animation: none; } }
    `}</style>
    <a className="tl-winter-shortcut" href={href} aria-label="Christmas and New Year offers" title="Christmas and New Year offers" style={{position:'fixed',right:12,top:96,zIndex:100,width:'clamp(56px, 5vw, 88px)',display:'block',textDecoration:'none'}}>
      <img src="https://okuravitxocyevkexfgi.supabase.co/storage/v1/object/public/Admin%20Staff/Others/Tennis%20Legacy%20dashboard%20icon.png" alt="Christmas offers" style={{width:'100%',height:'auto',display:'block'}} />
    </a>
    {popup && <div role="dialog" aria-modal="true" aria-label="Christmas and New Year offers" style={{position:'fixed',inset:0,zIndex:10000,background:'#0009',display:'flex',alignItems:'center',justifyContent:'center',padding:16}} onKeyDown={e=>{if(e.key==='Escape')setPopup(false)}}>
      <div style={{background:'white',borderRadius:14,width:'min(1080px, 96vw)',maxHeight:'90vh',display:'flex',flexDirection:'column',overflow:'hidden',fontFamily:'inherit',fontSize:14,color:'#123',boxShadow:'0 12px 48px #0005'}}>
        <header style={{display:'flex',alignItems:'center',justifyContent:'space-between',padding:'12px 24px',borderBottom:'1px solid #dce5eb',gap:12}}>
          <strong style={{fontSize:17}}>Christmas &amp; New Year Special</strong>
          <button autoFocus onClick={()=>setPopup(false)} aria-label="Close promotion" style={{width:36,height:36,border:'1px solid #dce5eb',borderRadius:8,background:'#f3f6f8',color:'#123',fontSize:24,cursor:'pointer'}}>×</button>
        </header>
        <div className="tl-winter-dialog-grid" style={{overflowY:'auto',minHeight:0,padding:'18px 24px',lineHeight:1.55}}>
          <img src={winterImage} alt="Christmas and New Year offers" style={{width:'100%',height:'auto',display:'block',borderRadius:8}} />
          <div>
          <h2 style={{fontSize:18,margin:'0 0 8px'}}>Celebrate the holidays with Tennis Legacy!</h2>
          <p>From December 24, 2026 through January 2, 2027, enjoy ten days of special offers for your tennis career.</p>
          <h3 style={{fontSize:15,marginTop:18}}>Premium membership — save up to 30%</h3>
          <ul style={{paddingLeft:22}}>
            <li><strong>3 months:</strong> <del style={{color:'#64748b'}}>€9.49</del> <strong style={{color:'#167044'}}>€7.59</strong> <strong style={{color:'#b42318'}}>−20%</strong> · 90 coins included.</li>
            <li><strong>6 months:</strong> <del style={{color:'#64748b'}}>€18.49</del> <strong style={{color:'#167044'}}>€13.87</strong> <strong style={{color:'#b42318'}}>−25%</strong> · 180 coins included.</li>
            <li><strong>12 months:</strong> <del style={{color:'#64748b'}}>€33.49</del> <strong style={{color:'#167044'}}>€23.44</strong> <strong style={{color:'#b42318'}}>−30%</strong> · 360 coins included.</li>
          </ul>
          <p>Discounts apply to the first billing period only. Regular renewal prices apply afterwards. The monthly Premium plan is not discounted.</p>
          </div>
          <div style={{gridColumn:'1 / -1',borderTop:'1px solid #dce5eb',paddingTop:12}}>
          <h3 style={{fontSize:15,marginTop:0,color:'#167044'}}>20% off all coin packages</h3>
          <p>Every coin package is discounted by 20% during the campaign. Purchased coins remain in your wallet until spent.</p>
          <h3 style={{fontSize:15,marginTop:18,color:'#167044'}}>Free national association activation</h3>
          <p>Eligible permanent-account players can activate a national association without the usual 30-coin fee during the campaign. Only one eligible founder is required. After the campaign the regular fee returns, but the one-founder rule remains.</p>
          <p>Guest accounts must register a permanent account before purchasing or founding an association.</p>
          <p>This announcement is shown only once per account during the campaign. You can return to the offers anytime using the Christmas shortcut.</p>
          </div>
        </div>
        <footer style={{padding:'12px 24px',borderTop:'1px solid #dce5eb',textAlign:'center',flexShrink:0}}>
          {preview && <p style={{margin:'0 0 8px'}}>LOCAL PREVIEW — payments disabled</p>}
          <a href={href} style={{display:'inline-block',background:'#12558a',color:'white',padding:'12px 32px',borderRadius:8,textDecoration:'none',fontFamily:'inherit',fontSize:14,fontWeight:600}}>View offers</a>
        </footer>
      </div>
    </div>}
  </>
}
