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
const support: Record<string, Record<string,string>> = {
  "en": {
    "title": "Game Support",
    "subtitle": "Administrator messages and bug reports",
    "subject": "Bug report resolved: {{page}}",
    "confirmed": "Fix confirmed. Thank you!",
    "reopened": "Your report has been reopened. The administrator has received your reply.",
    "unavailable": "This resolution is not currently awaiting feedback.",
    "question": "Has the reported issue been fixed?",
    "fixed": "Issue fixed",
    "persists": "Issue still exists",
    "describe": "Describe what is still not working",
    "send": "Send reply and reopen report",
    "failed": "Could not submit feedback. Please try again.",
    "empty": "No support messages yet."
  },
  "de": {
    "title": "Spiel-Support",
    "subtitle": "Administratornachrichten und Fehlerberichte",
    "subject": "Fehlerbericht gelöst: {{page}}",
    "confirmed": "Fehlerbehebung bestätigt. Vielen Dank!",
    "reopened": "Dein Bericht wurde erneut geöffnet. Der Administrator hat deine Antwort erhalten.",
    "unavailable": "Für diese Fehlerbehebung wird derzeit keine Rückmeldung erwartet.",
    "question": "Wurde der gemeldete Fehler behoben?",
    "fixed": "Fehler behoben",
    "persists": "Fehler besteht weiterhin",
    "describe": "Beschreibe, was noch nicht funktioniert",
    "send": "Antwort senden und Bericht erneut öffnen",
    "failed": "Rückmeldung konnte nicht gesendet werden. Bitte versuche es erneut.",
    "empty": "Noch keine Support-Nachrichten."
  },
  "sr": {
    "title": "Podrška igre",
    "subtitle": "Poruke administratora i prijave grešaka",
    "subject": "Greška ispravljena: {{page}}",
    "confirmed": "Ispravka potvrđena. Hvala!",
    "reopened": "Tvoja prijava je ponovo otvorena. Administrator je primio tvoj odgovor.",
    "unavailable": "Za ovo rešenje se trenutno ne očekuje odgovor.",
    "question": "Da li je prijavljena greška ispravljena?",
    "fixed": "Greška ispravljena",
    "persists": "Greška i dalje postoji",
    "describe": "Opiši šta i dalje ne radi",
    "send": "Pošalji odgovor i ponovo otvori prijavu",
    "failed": "Odgovor nije poslat. Pokušaj ponovo.",
    "empty": "Još nema poruka podrške."
  },
  "es": {
    "title": "Soporte del juego",
    "subtitle": "Mensajes del administrador e informes de errores",
    "subject": "Error resuelto: {{page}}",
    "confirmed": "Corrección confirmada. ¡Gracias!",
    "reopened": "Tu informe se ha reabierto. El administrador ha recibido tu respuesta.",
    "unavailable": "Esta resolución no está pendiente de respuesta.",
    "question": "¿Se ha solucionado el problema informado?",
    "fixed": "Problema solucionado",
    "persists": "El problema persiste",
    "describe": "Describe qué sigue sin funcionar",
    "send": "Enviar respuesta y reabrir informe",
    "failed": "No se pudo enviar la respuesta. Inténtalo de nuevo.",
    "empty": "Todavía no hay mensajes de soporte."
  },
  "fr": {
    "title": "Assistance du jeu",
    "subtitle": "Messages de l’administrateur et rapports de bugs",
    "subject": "Bug résolu : {{page}}",
    "confirmed": "Correction confirmée. Merci !",
    "reopened": "Ton rapport a été rouvert. L’administrateur a reçu ta réponse.",
    "unavailable": "Cette résolution n’attend actuellement aucun retour.",
    "question": "Le problème signalé a-t-il été corrigé ?",
    "fixed": "Problème résolu",
    "persists": "Le problème persiste",
    "describe": "Décris ce qui ne fonctionne toujours pas",
    "send": "Envoyer la réponse et rouvrir le rapport",
    "failed": "Impossible d’envoyer la réponse. Réessaie.",
    "empty": "Aucun message d’assistance pour le moment."
  },
  "it": {
    "title": "Supporto del gioco",
    "subtitle": "Messaggi dell’amministratore e segnalazioni di bug",
    "subject": "Bug risolto: {{page}}",
    "confirmed": "Correzione confermata. Grazie!",
    "reopened": "La tua segnalazione è stata riaperta. L’amministratore ha ricevuto la risposta.",
    "unavailable": "Questa risoluzione non è attualmente in attesa di risposta.",
    "question": "Il problema segnalato è stato risolto?",
    "fixed": "Problema risolto",
    "persists": "Il problema persiste",
    "describe": "Descrivi cosa non funziona ancora",
    "send": "Invia risposta e riapri la segnalazione",
    "failed": "Impossibile inviare la risposta. Riprova.",
    "empty": "Nessun messaggio di supporto."
  },
  "pt": {
    "title": "Suporte do jogo",
    "subtitle": "Mensagens do administrador e relatos de erros",
    "subject": "Erro resolvido: {{page}}",
    "confirmed": "Correção confirmada. Obrigado!",
    "reopened": "O teu relato foi reaberto. O administrador recebeu a tua resposta.",
    "unavailable": "Esta resolução não está a aguardar resposta.",
    "question": "O problema relatado foi resolvido?",
    "fixed": "Problema resolvido",
    "persists": "O problema persiste",
    "describe": "Descreve o que ainda não funciona",
    "send": "Enviar resposta e reabrir relato",
    "failed": "Não foi possível enviar a resposta. Tenta novamente.",
    "empty": "Ainda não há mensagens de suporte."
  },
  "ru": {
    "title": "Поддержка игры",
    "subtitle": "Сообщения администратора и отчёты об ошибках",
    "subject": "Ошибка исправлена: {{page}}",
    "confirmed": "Исправление подтверждено. Спасибо!",
    "reopened": "Ваш отчёт открыт повторно. Администратор получил ваш ответ.",
    "unavailable": "По этому исправлению сейчас не ожидается ответ.",
    "question": "Сообщённая проблема устранена?",
    "fixed": "Проблема устранена",
    "persists": "Проблема сохраняется",
    "describe": "Опишите, что по-прежнему не работает",
    "send": "Отправить ответ и открыть отчёт повторно",
    "failed": "Не удалось отправить ответ. Попробуйте ещё раз.",
    "empty": "Сообщений поддержки пока нет."
  }
}
const rescheduleCopy:Record<string,string[]> = {
  "en": [
    "Doubles match rescheduled",
    "Your doubles match at {{tournament_name}} has changed. Previous (game time): {{previous_schedule}}. New (game time): {{new_schedule}}. {{reason_text}} Your tactic locks one game hour before the new match time.",
    "Previous schedule (game time)",
    "New schedule (game time)",
    "Reason",
    "The scheduler recorded a scheduling conflict.",
    "No specific reason was recorded."
  ],
  "de": [
    "Doppel-Match neu angesetzt",
    "Dein Doppel-Match beim {{tournament_name}} wurde verlegt. Bisher (Spielzeit): {{previous_schedule}}. Neu (Spielzeit): {{new_schedule}}. {{reason_text}} Deine Taktik wird eine Spielstunde vor dem neuen Termin gesperrt.",
    "Bisheriger Termin (Spielzeit)",
    "Neuer Termin (Spielzeit)",
    "Grund",
    "Der Spielplaner hat einen Terminkonflikt festgestellt.",
    "Es wurde kein genauer Grund erfasst."
  ],
  "es": [
    "Partido de dobles reprogramado",
    "Tu partido de dobles en {{tournament_name}} ha cambiado. Antes (hora del juego): {{previous_schedule}}. Nuevo (hora del juego): {{new_schedule}}. {{reason_text}} La táctica se bloquea una hora de juego antes del nuevo partido.",
    "Horario anterior (hora del juego)",
    "Nuevo horario (hora del juego)",
    "Motivo",
    "El planificador registró un conflicto de horarios.",
    "No se registró un motivo específico."
  ],
  "fr": [
    "Match de double reprogrammé",
    "Votre match de double à {{tournament_name}} a été déplacé. Avant (heure du jeu) : {{previous_schedule}}. Nouveau (heure du jeu) : {{new_schedule}}. {{reason_text}} Votre tactique sera verrouillée une heure de jeu avant le nouveau match.",
    "Ancien horaire (heure du jeu)",
    "Nouvel horaire (heure du jeu)",
    "Motif",
    "Le planificateur a enregistré un conflit d’horaires.",
    "Aucun motif précis n’a été enregistré."
  ],
  "it": [
    "Partita di doppio riprogrammata",
    "La tua partita di doppio a {{tournament_name}} è stata spostata. Prima (orario di gioco): {{previous_schedule}}. Nuovo (orario di gioco): {{new_schedule}}. {{reason_text}} La tattica si blocca un’ora di gioco prima della nuova partita.",
    "Orario precedente (orario di gioco)",
    "Nuovo orario (orario di gioco)",
    "Motivo",
    "Il pianificatore ha registrato un conflitto di orari.",
    "Non è stato registrato un motivo specifico."
  ],
  "pt": [
    "Partida de duplas reagendada",
    "Sua partida de duplas em {{tournament_name}} mudou. Antes (hora do jogo): {{previous_schedule}}. Novo (hora do jogo): {{new_schedule}}. {{reason_text}} A tática é bloqueada uma hora de jogo antes da nova partida.",
    "Horário anterior (hora do jogo)",
    "Novo horário (hora do jogo)",
    "Motivo",
    "O agendador registrou um conflito de horários.",
    "Não foi registrado um motivo específico."
  ],
  "ru": [
    "Парный матч перенесён",
    "Ваш парный матч на {{tournament_name}} перенесён. Ранее (игровое время): {{previous_schedule}}. Новый срок (игровое время): {{new_schedule}}. {{reason_text}} Тактика блокируется за один игровой час до нового матча.",
    "Прежнее расписание (игровое время)",
    "Новое расписание (игровое время)",
    "Причина",
    "Планировщик зафиксировал конфликт расписания.",
    "Конкретная причина не указана."
  ],
  "sr": [
    "Meč dubla je pomeren",
    "Tvoj meč dubla na turniru {{tournament_name}} je pomeren. Prethodno (vreme igre): {{previous_schedule}}. Novo (vreme igre): {{new_schedule}}. {{reason_text}} Taktika se zaključava jedan sat igre pre novog meča.",
    "Prethodni termin (vreme igre)",
    "Novi termin (vreme igre)",
    "Razlog",
    "Planer je zabeležio preklapanje termina.",
    "Tačan razlog nije zabeležen."
  ]
}
type Branch = Record<string,unknown>
const object=(value:unknown):Branch=>value&&typeof value==='object'?value as Branch:{}
export function withRecentInterface(locale:string,base:Branch){
 const [liveMatch,openNextMatch,sponsoredOnly,noSponsoredEquipment]=text[locale]??text.en
 const equipment=object(base.equipmentPage),ui=object(equipment.ui),marketplace=object(ui.marketplace)
 const notifications=object(base.notifications),[title,message,previousSchedule,newSchedule,reason,conflict,unspecified]=rescheduleCopy[locale]??rescheduleCopy.en
 return {...base,
  notifications:{...notifications,templates:{...object(notifications.templates),doubles_match_rescheduled:{title,message}},context:{...object(notifications.context),previousSchedule,newSchedule,rescheduleReason:reason},rescheduleReasons:{conflict,unspecified}},
  inbox:{...object(base.inbox),support:support[locale]??support.en},
  overviewPage:{...object(base.overviewPage),liveMatch,openNextMatch},
  equipmentPage:{...equipment,ui:{...ui,marketplace:{...marketplace,sponsoredOnly,noSponsoredEquipment}}},
 }
}
