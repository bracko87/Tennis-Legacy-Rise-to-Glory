const labels:Record<string,string[]>={
  "en": [
    "Loading challenge…",
    "Reward challenge not available yet.",
    "Request could not be completed. Refresh and try again.",
    "Refresh",
    "Wallet"
  ],
  "de": [
    "Challenge wird geladen…",
    "Belohnungs-Challenge noch nicht verfügbar.",
    "Anfrage fehlgeschlagen. Aktualisiere und versuche es erneut.",
    "Aktualisieren",
    "Guthaben"
  ],
  "es": [
    "Cargando desafío…",
    "Desafío de recompensas aún no disponible.",
    "No se pudo completar. Actualiza e inténtalo de nuevo.",
    "Actualizar",
    "Saldo"
  ],
  "fr": [
    "Chargement du défi…",
    "Défi de récompenses indisponible.",
    "La demande a échoué. Actualisez et réessayez.",
    "Actualiser",
    "Portefeuille"
  ],
  "it": [
    "Caricamento sfida…",
    "Sfida a premi non ancora disponibile.",
    "Richiesta non riuscita. Aggiorna e riprova.",
    "Aggiorna",
    "Saldo"
  ],
  "pt": [
    "Carregando desafio…",
    "Desafio de recompensas ainda indisponível.",
    "Não foi possível concluir. Atualize e tente novamente.",
    "Atualizar",
    "Saldo"
  ],
  "ru": [
    "Загрузка испытания…",
    "Испытание с наградами пока недоступно.",
    "Не удалось выполнить запрос. Обновите и повторите.",
    "Обновить",
    "Кошелёк"
  ],
  "sr": [
    "Učitavanje izazova…",
    "Nagradni izazov još nije dostupan.",
    "Zahtev nije uspeo. Osveži i pokušaj ponovo.",
    "Osveži",
    "Novčanik"
  ]
}
export const tennisVoteLiveCopy=(locale:string)=>labels[locale]||labels.en
