const labels:Record<string,string[]>={
  "en": [
    "Loading challenge…",
    "Reward challenge not available yet.",
    "Request could not be completed. Refresh and try again.",
    "Refresh",
    "Wallet",
    "Coins received!",
    "Your voting reward has been added to your wallet.",
    "Balance after credit",
    "OK"
  ],
  "de": [
    "Challenge wird geladen…",
    "Belohnungs-Challenge noch nicht verfügbar.",
    "Anfrage fehlgeschlagen. Aktualisiere und versuche es erneut.",
    "Aktualisieren",
    "Guthaben",
    "Coins erhalten!",
    "Deine Abstimmungsbelohnung wurde deinem Guthaben gutgeschrieben.",
    "Guthaben nach Gutschrift",
    "OK"
  ],
  "es": [
    "Cargando desafío…",
    "Desafío de recompensas aún no disponible.",
    "No se pudo completar. Actualiza e inténtalo de nuevo.",
    "Actualizar",
    "Saldo",
    "¡Coins recibidas!",
    "Tu recompensa de votación se ha añadido a tu saldo.",
    "Saldo tras el abono",
    "Aceptar"
  ],
  "fr": [
    "Chargement du défi…",
    "Défi de récompenses indisponible.",
    "La demande a échoué. Actualisez et réessayez.",
    "Actualiser",
    "Portefeuille",
    "Coins reçues !",
    "Ta récompense de vote a été créditée sur ton portefeuille.",
    "Solde après crédit",
    "OK"
  ],
  "it": [
    "Caricamento sfida…",
    "Sfida a premi non ancora disponibile.",
    "Richiesta non riuscita. Aggiorna e riprova.",
    "Aggiorna",
    "Saldo",
    "Coins ricevute!",
    "Il premio di voto è stato accreditato sul tuo saldo.",
    "Saldo dopo l'accredito",
    "OK"
  ],
  "pt": [
    "Carregando desafio…",
    "Desafio de recompensas ainda indisponível.",
    "Não foi possível concluir. Atualize e tente novamente.",
    "Atualizar",
    "Saldo",
    "Coins recebidas!",
    "A recompensa de votação foi creditada na sua carteira.",
    "Saldo após o crédito",
    "OK"
  ],
  "ru": [
    "Загрузка испытания…",
    "Испытание с наградами пока недоступно.",
    "Не удалось выполнить запрос. Обновите и повторите.",
    "Обновить",
    "Кошелёк",
    "Монеты получены!",
    "Награда за голосование зачислена в ваш кошелёк.",
    "Баланс после зачисления",
    "ОК"
  ],
  "sr": [
    "Učitavanje izazova…",
    "Nagradni izazov još nije dostupan.",
    "Zahtev nije uspeo. Osveži i pokušaj ponovo.",
    "Osveži",
    "Novčanik",
    "Coins primljeni!",
    "Nagrada za glasanje je uplaćena u tvoj novčanik.",
    "Stanje nakon uplate",
    "U redu"
  ]
}
export const tennisVoteLiveCopy=(locale:string)=>labels[locale]||labels.en
