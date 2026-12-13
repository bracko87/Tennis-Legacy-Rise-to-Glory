const labels:Record<string,string[]>={
  "en": [
    "Loading challenge…",
    "Reward challenge not available yet.",
    "Request could not be completed. Refresh and try again.",
    "Refresh",
    "Wallet",
    "Website verification required",
    "Waiting for website verification",
    "Open voting website",
    "Next vote:"
  ],
  "de": [
    "Challenge wird geladen…",
    "Belohnungs-Challenge noch nicht verfügbar.",
    "Anfrage fehlgeschlagen. Aktualisiere und versuche es erneut.",
    "Aktualisieren",
    "Guthaben",
    "Bestätigung durch die Website erforderlich",
    "Warte auf Website-Bestätigung",
    "Abstimmungsseite öffnen",
    "Nächste Abstimmung:"
  ],
  "es": [
    "Cargando desafío…",
    "Desafío de recompensas aún no disponible.",
    "No se pudo completar. Actualiza e inténtalo de nuevo.",
    "Actualizar",
    "Saldo",
    "Verificación del sitio requerida",
    "Esperando verificación del sitio",
    "Abrir sitio de votación",
    "Próximo voto:"
  ],
  "fr": [
    "Chargement du défi…",
    "Défi de récompenses indisponible.",
    "La demande a échoué. Actualisez et réessayez.",
    "Actualiser",
    "Portefeuille",
    "Vérification du site requise",
    "En attente de vérification du site",
    "Ouvrir le site de vote",
    "Prochain vote :"
  ],
  "it": [
    "Caricamento sfida…",
    "Sfida a premi non ancora disponibile.",
    "Richiesta non riuscita. Aggiorna e riprova.",
    "Aggiorna",
    "Saldo",
    "Verifica del sito richiesta",
    "In attesa della verifica del sito",
    "Apri il sito di voto",
    "Prossimo voto:"
  ],
  "pt": [
    "Carregando desafio…",
    "Desafio de recompensas ainda indisponível.",
    "Não foi possível concluir. Atualize e tente novamente.",
    "Atualizar",
    "Saldo",
    "Verificação do site necessária",
    "Aguardando verificação do site",
    "Abrir site de votação",
    "Próximo voto:"
  ],
  "ru": [
    "Загрузка испытания…",
    "Испытание с наградами пока недоступно.",
    "Не удалось выполнить запрос. Обновите и повторите.",
    "Обновить",
    "Кошелёк",
    "Требуется подтверждение сайта",
    "Ожидание подтверждения сайта",
    "Открыть сайт голосования",
    "Следующий голос:"
  ],
  "sr": [
    "Učitavanje izazova…",
    "Nagradni izazov još nije dostupan.",
    "Zahtev nije uspeo. Osveži i pokušaj ponovo.",
    "Osveži",
    "Novčanik",
    "Potrebna je potvrda sajta",
    "Čeka se potvrda sajta",
    "Otvori sajt za glasanje",
    "Sledeće glasanje:"
  ]
}
export const tennisVoteLiveCopy=(locale:string)=>labels[locale]||labels.en
