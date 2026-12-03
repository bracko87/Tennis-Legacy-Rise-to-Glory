import { Car, ChevronLeft, ChevronRight, House, LockKeyhole, TrendingUp } from 'lucide-react'
import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router'
import { useCommerce } from '../../hooks/useCommerce'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { supabase } from '../../lib/supabase'

type Asset = { id: string; category: string; name: string; city: string | null; country_code: string | null; image_url: string }
type Preview = { assets: Asset[]; investment_count: number; investment_value: number }

function PreviewImage({ asset }: { asset: Asset }) {
  const [src, setSrc] = useState('')
  useEffect(() => {
    let active = true
    setSrc('')
    const source = asset.image_url || ''
    if (source.startsWith('storage://')) {
      const path = source.slice('storage://'.length)
      const slash = path.indexOf('/')
      if (slash > 0) void supabase.storage.from(path.slice(0, slash)).createSignedUrl(path.slice(slash + 1), 3600).then(({ data }) => { if (active) setSrc(data?.signedUrl ?? '') })
    } else if (source.startsWith('https://') || source.startsWith('/')) setSrc(source)
    return () => { active = false }
  }, [asset.image_url])
  return <div className="tlg-private-preview-image">
    {['apartment', 'house_villa'].includes(asset.category) ? <House size={32} aria-hidden="true" /> : <Car size={32} aria-hidden="true" />}
    {src && <img src={src} alt={asset.name} loading="lazy" onError={() => setSrc('')} />}
  </div>
}

function AssetGroup({ assets, kind, isPremium }: { assets: Asset[]; kind: 'property' | 'transport'; isPremium: boolean }) {
  const { t } = useTranslation()
  const [index, setIndex] = useState(0)
  const current = assets[index % Math.max(1, assets.length)]
  const move = (offset: number) => setIndex(value => (value + offset + assets.length) % Math.max(1, assets.length))
  const route = '/game/private-life'
  const Icon = kind === 'property' ? House : Car
  const label = kind === 'property' ? t('overviewPage.privateLifeProperties', { defaultValue: 'Apartments & houses' }) : t('overviewPage.privateLifeTransport', { defaultValue: 'Cars, yachts & private planes' })
  return <section className="tlg-private-preview-group">
    <div className="tlg-private-preview-controls">
      <strong>{label}</strong>
      {assets.length > 0 && <div>
        <button type="button" onClick={() => move(-1)} disabled={assets.length < 2} aria-label={t('overviewPage.privateLifePrevious', { defaultValue: 'Previous asset' })}><ChevronLeft size={15} /></button>
        <span>{index % assets.length + 1} / {assets.length}</span>
        <button type="button" onClick={() => move(1)} disabled={assets.length < 2} aria-label={t('overviewPage.privateLifeNext', { defaultValue: 'Next asset' })}><ChevronRight size={15} /></button>
      </div>}
    </div>
    {current ? <Link to={route} className="tlg-private-preview-asset" key={current.id}>
      <PreviewImage asset={current} />
      <div><strong>{current.name}</strong><small>{current.city ? [current.city, current.country_code].filter(Boolean).join(', ') : t(`privateLifePage.categories.${current.category}`, { defaultValue: current.category })}</small></div>
    </Link> : <Link to={route} className="tlg-private-preview-placeholder">
      <Icon size={28} aria-hidden="true" />
      <div><strong>{t('privateLifePage.assets.emptyTitle')}</strong><small>{t('privateLifePage.assets.emptyBody')}</small>{!isPremium && <small className="tlg-private-preview-premium-note">{t('privateLifePage.premium.view')}</small>}</div>
      <ChevronRight size={14} />
    </Link>}
  </section>
}

export default function PrivateLifeOverviewCard({ playerId }: { playerId: string }) {
  const { t } = useTranslation()
  const { formatCurrency } = useLocalization()
  const { isPremium, loading: premiumLoading } = useCommerce()
  const [preview, setPreview] = useState<Preview | null>(null)
  const [error, setError] = useState(false)
  useEffect(() => {
    let active = true
    setPreview(null); setError(false)
    const load = async () => {
      const { data, error: rpcError } = await supabase.rpc('get_overview_private_life_preview_v1')
      if (!active) return
      if (rpcError || !data) setError(true)
      else { setPreview(data as Preview); setError(false) }
    }
    void load()
    const refresh = () => { if (document.visibilityState === 'visible') void load() }
    const timer = window.setInterval(refresh, 60000)
    document.addEventListener('visibilitychange', refresh)
    return () => { active = false; window.clearInterval(timer); document.removeEventListener('visibilitychange', refresh) }
  }, [playerId])

  const assets = preview?.assets ?? []
  const properties = assets.filter(asset => ['apartment', 'house_villa'].includes(asset.category))
  const transport = assets.filter(asset => ['car', 'yacht', 'private_jet'].includes(asset.category))
  const route = '/game/private-life'
  return <article className="tlg-overview-panel tlg-overview-private-life-card">
    <div className="tlg-overview-panel-head">
      <div><span>{t('privateLifePage.hero.eyebrow')}</span><h3>{t('privateLifePage.title')}</h3></div>
      <Link className="tlg-overview-link" to={route}>{!premiumLoading && !isPremium ? <><LockKeyhole size={12} />{t('overviewPage.privateLifeAccess', { defaultValue: 'Access' })}</> : t('overviewPage.open')} <ChevronRight size={14} /></Link>
    </div>
    <div className="tlg-private-preview-body tlg-private-preview-stacked">
      {preview ? <>
        <AssetGroup assets={properties} kind="property" isPremium={isPremium} />
        <AssetGroup assets={transport} kind="transport" isPremium={isPremium} />
        <Link to={route} className="tlg-private-preview-investments">
          <TrendingUp size={18} /><div><strong>{t('privateLifePage.metrics.investments')}</strong><small>{preview.investment_count > 0 ? t('overviewPage.privateLifeHoldings', { count: preview.investment_count, defaultValue: '{{count}} holdings' }) : t('overviewPage.privateLifeNoInvestments', { defaultValue: 'No investments yet' })}</small></div>
          <b>{formatCurrency(Number(preview.investment_value), 'USD')}</b><ChevronRight size={14} />
        </Link>
        <Link to={route} className="tlg-private-preview-cta">{!premiumLoading && !isPremium ? t('privateLifePage.premium.view') : t('overviewPage.privateLifeExplore', { defaultValue: 'Explore Private Life' })} <ChevronRight size={14} /></Link>
      </> : <div className="tlg-private-preview-empty"><House size={28} /><span>{error ? t('privateLifePage.loadError') : t('privateLifePage.loading')}</span></div>}
    </div>
  </article>
}
