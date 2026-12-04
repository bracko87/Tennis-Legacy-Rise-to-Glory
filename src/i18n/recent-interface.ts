// Preserve older translations and English fallback; supply missing recent interface labels explicitly.
const text:Record<string,string[]> = {
  "en": [
    "Live match",
    "Open next match",
    "Sponsored equipment only",
    "No equipment covered by your active technical sponsors in this category."
  ],
  "de": [
    "Live-Match",
    "Nächstes Match öffnen",
    "Nur gesponserte Ausrüstung",
    "In dieser Kategorie gibt es keine Ausrüstung, die deine aktiven technischen Sponsoren abdecken."
  ],
  "sr": [
    "Meč uživo",
    "Otvori sledeći meč",
    "Samo sponzorisana oprema",
    "U ovoj kategoriji nema opreme koju pokrivaju tvoji aktivni tehnički sponzori."
  ],
  "fr": [
    "Match en direct",
    "Ouvrir le prochain match",
    "Équipement sponsorisé uniquement",
    "Aucun équipement couvert par vos sponsors techniques actifs dans cette catégorie."
  ],
  "es": [
    "Partido en directo",
    "Abrir el próximo partido",
    "Solo equipo patrocinado",
    "No hay equipamiento cubierto por tus patrocinadores técnicos activos en esta categoría."
  ],
  "it": [
    "Partita in diretta",
    "Apri la prossima partita",
    "Solo attrezzatura sponsorizzata",
    "Nessuna attrezzatura coperta dai tuoi sponsor tecnici attivi in questa categoria."
  ],
  "pt": [
    "Partida ao vivo",
    "Abrir a próxima partida",
    "Apenas equipamento patrocinado",
    "Nenhum equipamento coberto pelos seus patrocinadores técnicos ativos nesta categoria."
  ],
  "ru": [
    "Матч в эфире",
    "Открыть следующий матч",
    "Только спонсорская экипировка",
    "В этой категории нет экипировки, покрываемой вашими активными техническими спонсорами."
  ]
}
type Branch = Record<string,unknown>
const object=(value:unknown):Branch=>value&&typeof value==='object'?value as Branch:{}
export function withRecentInterface(locale:string,base:Branch){
 const [liveMatch,openNextMatch,sponsoredOnly,noSponsoredEquipment]=text[locale]??text.en
 const equipment=object(base.equipmentPage),ui=object(equipment.ui),marketplace=object(ui.marketplace)
 return {...base,
  overviewPage:{...object(base.overviewPage),liveMatch,openNextMatch},
  equipmentPage:{...equipment,ui:{...ui,marketplace:{...marketplace,sponsoredOnly,noSponsoredEquipment}}},
 }
}
