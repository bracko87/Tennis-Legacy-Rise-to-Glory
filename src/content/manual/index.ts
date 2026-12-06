import { TENNIS_FACEBOOK_URL, TENNIS_DISCORD_INVITE_URL } from '../../lib/communityLinks'
import type { GameManualDocument, ManualChapter } from './types'
import { extendLiveManual, liveManualCopy } from './live-match-update'
import { manualCoreChaptersIt } from './manual.it.core'
import { manualCompetitionChaptersIt } from './manual.it.competition'
import { manualCoreChapters } from './manual.en.core'
import { manualCompetitionChapters } from './manual.en.competition'
import { manualCareerChapters } from './manual.en.career'
import { manualCoreChaptersSr } from './manual.sr.core'
import { manualCompetitionChaptersSr } from './manual.sr.competition'
import { manualCareerChaptersSr } from './manual.sr.career'
import { manualCoreChaptersDe } from './manual.de.core'
import { manualCompetitionChaptersDe } from './manual.de.competition'
import { manualCareerChaptersDe } from './manual.de.career'

const englishManual: GameManualDocument = {
  meta: {
    title: 'Tennis Legacy: Rise to Glory - Full Game Manual',
    shortTitle: 'Full Game Manual',
    language: 'English',
    locale: 'en',
    version: '1.1',
    updated: '2026-12-04',
    sourceNotice: 'English is the source edition. The live match guide and recent interface updates are available in all eight game languages.',
  },
  chapters: [
    ...manualCoreChapters,
    ...manualCompetitionChapters,
    ...manualCareerChapters,
  ],
}

const serbianManual: GameManualDocument = {
  meta: {
    title: 'Tennis Legacy: Rise to Glory - Kompletan priručnik igre',
    shortTitle: 'Kompletan priručnik',
    language: 'Srpski (latinica)',
    locale: 'sr',
    version: '1.1',
    updated: '2026-12-04',
    sourceNotice: 'Srpsko izdanje prati iste identifikatore poglavlja i odeljaka kao engleski izvor i koristi srpsku latinicu.',
  },
  chapters: [
    ...manualCoreChaptersSr,
    ...manualCompetitionChaptersSr,
    ...manualCareerChaptersSr,
  ],
}

const germanManual: GameManualDocument = {
  meta: {
    title: 'Tennis Legacy: Rise to Glory - Vollständiges Spielhandbuch',
    shortTitle: 'Vollständiges Spielhandbuch',
    language: 'Deutsch',
    locale: 'de',
    version: '1.1',
    updated: '2026-12-04',
    sourceNotice: 'Die deutsche Ausgabe verwendet dieselben Kapitel- und Abschnittskennungen wie die englische Ausgangsausgabe.',
  },
  chapters: [
    ...manualCoreChaptersDe,
    ...manualCompetitionChaptersDe,
    ...manualCareerChaptersDe,
  ],
}

const MANUALS: Record<string, GameManualDocument> = {
  en: englishManual,
  sr: serbianManual,
  de: germanManual,
  it: {
    meta:{...englishManual.meta,title:'Tennis Legacy: Rise to Glory - Manuale completo',shortTitle:'Manuale completo',language:'Italiano',locale:'it',sourceNotice:liveManualCopy.it.fallback},
    chapters:[...manualCoreChaptersIt,...manualCompetitionChaptersIt,...manualCareerChapters],
  },
  fr: {...englishManual,meta:{...englishManual.meta,title:'Tennis Legacy: Rise to Glory - Manuel complet',shortTitle:'Manuel complet',locale:'fr',language:'Français',sourceNotice:liveManualCopy.fr.fallback}},
  es: {...englishManual,meta:{...englishManual.meta,title:'Tennis Legacy: Rise to Glory - Manual completo',shortTitle:'Manual completo',locale:'es',language:'Español',sourceNotice:liveManualCopy.es.fallback}},
  pt: {...englishManual,meta:{...englishManual.meta,title:'Tennis Legacy: Rise to Glory - Manual completo',shortTitle:'Manual completo',locale:'pt',language:'Português',sourceNotice:liveManualCopy.pt.fallback}},
  ru: {...englishManual,meta:{...englishManual.meta,title:'Tennis Legacy: Rise to Glory - Полное руководство',shortTitle:'Полное руководство',locale:'ru',language:'Русский',sourceNotice:liveManualCopy.ru.fallback}},
}

const communityTitles: Record<string,string> = {"en":"Official community channels","de":"Offizielle Community-Kanäle","sr":"Zvanični kanali zajednice","es":"Canales oficiales de la comunidad","it":"Canali ufficiali della comunità","fr":"Canaux officiels de la communauté","ru":"Официальные каналы сообщества","pt":"Canais oficiais da comunidade"}
const communityFacebookLabels: Record<string,string> = {"en":"Follow us on Facebook","de":"Folge uns auf Facebook","sr":"Prati nas na Facebooku","es":"Síguenos en Facebook","it":"Seguici su Facebook","fr":"Suivez-nous sur Facebook","ru":"Следите за нами в Facebook","pt":"Siga-nos no Facebook"}

// Keep chapter IDs and order identical, even for editions with older English fallback chapters.
for(const [locale,manual] of Object.entries(MANUALS)){
  const localized=new Map(manual.chapters.map(ch=>[ch.id,ch]))
  const chapters=englishManual.chapters.map(ch=>localized.get(ch.id)??ch)
  MANUALS[locale]={...manual,meta:{...manual.meta,updated:'2026-12-06'},chapters:extendLiveManual(chapters,locale,false).map(ch=>ch.id==='getting-started'?{...ch,sections:[...ch.sections,{title:communityTitles[locale]??communityTitles.en,links:[{label:'Discord',href:TENNIS_DISCORD_INVITE_URL},{label:communityFacebookLabels[locale]??communityFacebookLabels.en,href:TENNIS_FACEBOOK_URL}]}]}:ch)}
}
export function getGameManual(locale = 'en'): GameManualDocument {
  return MANUALS[locale] ?? MANUALS.en
}

export function getGameManualChapter(locale: string, chapterId: string): ManualChapter | undefined {
  return getGameManual(locale).chapters.find((chapter) => chapter.id === chapterId)
}

export type { GameManualDocument, ManualChapter, ManualSection, ManualLink, ManualTable } from './types'
