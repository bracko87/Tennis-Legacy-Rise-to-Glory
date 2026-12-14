-- TVC-005 candidate: isolated review only, no production deployment.
create table public.tennis_vote_notice_copy_v1 (
 code text not null, locale text not null, title text not null, message text not null,
 primary key(code,locale)
);
insert into public.tennis_vote_notice_copy_v1(code,locale,title,message) values
('enrolled','en','Challenge activated','Complete the eligible voting sites each UTC day.'),
('day2','en','3 Coins pending','Your first milestone is reached. Complete seven days to secure the reward.'),
('day4','en','6 Coins pending','Keep your streak to secure the seven-day reward.'),
('day7','en','10 Coins secured','Your seven-day reward is in your wallet.'),
('day30','en','30-day reward earned','Your cycle totals 45 Coins and includes a ten-day Premium reward.'),
('reset','en','Voting streak reset','A missed day cancelled pending Coins. Previously secured rewards are unchanged.'),
('reminder','en','Voting reminder','Complete today''s eligible sites before 00:00 UTC, respecting their rules.'),
('premium_active','en','Earned Premium active','Your voting reward access has started or resumed.'),
('premium_queued','en','Earned Premium queued','Your reward is reserved until existing Premium ends.'),
('suspended','en','Voting participation suspended','Your challenge is suspended. Contact support for details.'),
('restored','en','Voting participation restored','You can participate in the challenge again.'),
('enrolled','de','Challenge aktiviert','Schließe die berechtigten Abstimmungen jeden UTC-Tag ab.'),
('day2','de','3 Coins ausstehend','Erster Meilenstein erreicht. Schließe sieben Tage ab, um die Belohnung zu sichern.'),
('day4','de','6 Coins ausstehend','Setze deine Serie fort, um die Sieben-Tage-Belohnung zu sichern.'),
('day7','de','10 Coins gesichert','Die Sieben-Tage-Belohnung ist in deinem Guthaben.'),
('day30','de','30-Tage-Belohnung verdient','Dein Zyklus umfasst 45 Coins und zehn Tage Premium.'),
('reset','de','Abstimmungsserie zurückgesetzt','Ein verpasster Tag hat ausstehende Coins gelöscht. Gesicherte Belohnungen bleiben erhalten.'),
('reminder','de','Abstimmungserinnerung','Schließe die heutigen Abstimmungen vor 00:00 UTC gemäß den Seitenregeln ab.'),
('premium_active','de','Verdientes Premium aktiv','Dein Premium aus Abstimmungen wurde gestartet oder fortgesetzt.'),
('premium_queued','de','Verdientes Premium vorgemerkt','Deine Belohnung bleibt bis zum Ende des bestehenden Premium vorgemerkt.'),
('suspended','de','Teilnahme gesperrt','Deine Challenge ist gesperrt. Wende dich an den Support.'),
('restored','de','Teilnahme wiederhergestellt','Du kannst wieder an der Challenge teilnehmen.'),
('enrolled','es','Desafío activado','Completa los sitios elegibles cada día UTC.'),
('day2','es','3 Coins pendientes','Primer hito alcanzado. Completa siete días para asegurar la recompensa.'),
('day4','es','6 Coins pendientes','Mantén la racha para asegurar la recompensa de siete días.'),
('day7','es','10 Coins aseguradas','La recompensa de siete días está en tu saldo.'),
('day30','es','Recompensa de 30 días','Tu ciclo suma 45 Coins y diez días de Premium.'),
('reset','es','Racha reiniciada','Un día perdido anuló las Coins pendientes. Las recompensas aseguradas se conservan.'),
('reminder','es','Recordatorio de votación','Completa los sitios de hoy antes de las 00:00 UTC respetando sus reglas.'),
('premium_active','es','Premium ganado activo','Tu acceso Premium de votación comenzó o se reanudó.'),
('premium_queued','es','Premium ganado en espera','La recompensa se reserva hasta que termine el Premium actual.'),
('suspended','es','Participación suspendida','El desafío está suspendido. Contacta con soporte.'),
('restored','es','Participación restaurada','Puedes volver a participar en el desafío.'),
('enrolled','fr','Défi activé','Complétez les sites éligibles chaque jour UTC.'),
('day2','fr','3 Coins en attente','Premier palier atteint. Terminez sept jours pour obtenir la récompense.'),
('day4','fr','6 Coins en attente','Poursuivez votre série pour obtenir la récompense de sept jours.'),
('day7','fr','10 Coins acquis','Votre récompense de sept jours est dans votre portefeuille.'),
('day30','fr','Récompense de 30 jours','Votre cycle totalise 45 Coins et dix jours de Premium.'),
('reset','fr','Série réinitialisée','Un jour manqué annule les Coins en attente. Les récompenses acquises sont conservées.'),
('reminder','fr','Rappel de vote','Complétez les sites du jour avant 00 h UTC en respectant leurs règles.'),
('premium_active','fr','Premium gagné actif','Votre accès Premium par les votes a commencé ou repris.'),
('premium_queued','fr','Premium gagné en attente','La récompense est réservée jusqu’à la fin du Premium actuel.'),
('suspended','fr','Participation suspendue','Votre défi est suspendu. Contactez l’assistance.'),
('restored','fr','Participation rétablie','Vous pouvez à nouveau participer au défi.'),
('enrolled','it','Sfida attivata','Completa i siti idonei ogni giorno UTC.'),
('day2','it','3 Coins in attesa','Primo traguardo raggiunto. Completa sette giorni per assicurarti il premio.'),
('day4','it','6 Coins in attesa','Continua la serie per assicurarti il premio di sette giorni.'),
('day7','it','10 Coins ottenuti','Il premio di sette giorni è nel tuo saldo.'),
('day30','it','Premio di 30 giorni','Il ciclo totalizza 45 Coins e dieci giorni di Premium.'),
('reset','it','Serie azzerata','Un giorno saltato annulla i Coins in attesa. I premi già ottenuti restano.'),
('reminder','it','Promemoria di voto','Completa i siti di oggi entro le 00:00 UTC rispettando le regole.'),
('premium_active','it','Premium ottenuto attivo','L’accesso Premium da votazioni è iniziato o ripreso.'),
('premium_queued','it','Premium ottenuto in attesa','Il premio è riservato fino alla fine del Premium attuale.'),
('suspended','it','Partecipazione sospesa','La sfida è sospesa. Contatta l’assistenza.'),
('restored','it','Partecipazione ripristinata','Puoi partecipare di nuovo alla sfida.'),
('enrolled','pt','Desafio ativado','Conclua os sites elegíveis a cada dia UTC.'),
('day2','pt','3 Coins pendentes','Primeira meta atingida. Complete sete dias para garantir a recompensa.'),
('day4','pt','6 Coins pendentes','Mantenha a sequência para garantir a recompensa de sete dias.'),
('day7','pt','10 Coins garantidas','A recompensa de sete dias está no seu saldo.'),
('day30','pt','Recompensa de 30 dias','O ciclo totaliza 45 Coins e dez dias de Premium.'),
('reset','pt','Sequência reiniciada','Um dia perdido cancelou as Coins pendentes. As recompensas garantidas permanecem.'),
('reminder','pt','Lembrete de votação','Conclua os sites de hoje antes de 00:00 UTC, respeitando as regras.'),
('premium_active','pt','Premium conquistado ativo','Seu acesso Premium por votação começou ou foi retomado.'),
('premium_queued','pt','Premium conquistado em espera','A recompensa fica reservada até o fim do Premium atual.'),
('suspended','pt','Participação suspensa','Seu desafio está suspenso. Contate o suporte.'),
('restored','pt','Participação restaurada','Você pode participar do desafio novamente.'),
('enrolled','ru','Испытание активировано','Завершайте голосования на допустимых сайтах каждый день UTC.'),
('day2','ru','3 Coins ожидают','Первый этап пройден. Завершите семь дней для получения награды.'),
('day4','ru','6 Coins ожидают','Продолжайте серию для получения награды за семь дней.'),
('day7','ru','10 Coins получены','Награда за семь дней зачислена в кошелёк.'),
('day30','ru','Награда за 30 дней','За цикл получено 45 Coins и десять дней Premium.'),
('reset','ru','Серия сброшена','Пропущенный день отменил ожидающие Coins. Полученные награды сохранены.'),
('reminder','ru','Напоминание о голосовании','Завершите сегодняшние голосования до 00:00 UTC с соблюдением правил сайтов.'),
('premium_active','ru','Заработанный Premium активен','Доступ Premium за голосование начался или возобновился.'),
('premium_queued','ru','Заработанный Premium в очереди','Награда сохранена до окончания текущего Premium.'),
('suspended','ru','Участие приостановлено','Испытание приостановлено. Обратитесь в поддержку.'),
('restored','ru','Участие восстановлено','Вы снова можете участвовать в испытании.'),
('enrolled','sr','Izazov aktiviran','Završi glasanja na odgovarajućim sajtovima svakog UTC dana.'),
('day2','sr','3 Coins na čekanju','Prvi cilj je dostignut. Završi sedam dana za sigurnu nagradu.'),
('day4','sr','6 Coins na čekanju','Nastavi niz da osiguraš sedmodnevnu nagradu.'),
('day7','sr','10 Coins osigurano','Sedmodnevna nagrada je u tvom novčaniku.'),
('day30','sr','Nagrada za 30 dana','Ciklus donosi ukupno 45 Coins i deset dana Premiuma.'),
('reset','sr','Niz glasanja poništen','Propušten dan poništava Coins na čekanju. Osigurane nagrade ostaju.'),
('reminder','sr','Podsetnik za glasanje','Završi današnja glasanja pre 00:00 UTC uz poštovanje pravila sajtova.'),
('premium_active','sr','Zarađeni Premium aktivan','Premium iz glasanja je aktiviran ili nastavljen.'),
('premium_queued','sr','Zarađeni Premium na čekanju','Nagrada je rezervisana do isteka postojećeg Premiuma.'),
('suspended','sr','Učešće suspendovano','Izazov je suspendovan. Obrati se podršci.'),
('restored','sr','Učešće obnovljeno','Ponovo možeš učestvovati u izazovu.');
insert into public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
select 'community.vote.'||code,'account',title,'Voting challenge',code,'Voting milestone or maintenance','transactional outbox','tennis_vote',title,message,'/game/overview',
 case when code in ('reset','suspended','reminder') then 'warning' else 'success' end,true,false,false,code='reminder',true
from public.tennis_vote_notice_copy_v1 where locale='en';
create table public.tennis_vote_notice_outbox_v1 (
 user_id uuid not null references auth.users(id) on delete cascade,
 event_key text not null, code text not null,
 created_at timestamptz not null default now(), delivered_at timestamptz,
 attempts integer not null default 0, next_attempt_at timestamptz not null default now(),
 last_error text, primary key(user_id,event_key)
);
create index tennis_vote_notice_due_v1 on public.tennis_vote_notice_outbox_v1(next_attempt_at,created_at) where delivered_at is null;
create table public.tennis_vote_admin_audit_v1 (
 id uuid primary key default gen_random_uuid(), actor_id uuid not null,
 user_id uuid not null, suspended boolean not null, reason text not null,
 created_at timestamptz not null default now()
);
do $acl$
declare t text;
begin
 foreach t in array array['tennis_vote_notice_copy_v1','tennis_vote_notice_outbox_v1','tennis_vote_admin_audit_v1'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
  execute format('grant select,insert,update on public.%I to service_role',t);
 end loop;
end $acl$;
-- Audit entries are append-only for the service role.
revoke update on public.tennis_vote_admin_audit_v1 from service_role;
create function tennis_vote_private.queue_notice(p_user uuid,p_code text,p_key text)
returns void language sql security invoker set search_path='' as $queue$
 insert into public.tennis_vote_notice_outbox_v1(user_id,code,event_key)
 values(p_user,p_code,'tennis-vote:v1:'||p_code||':'||p_key) on conflict do nothing;
$queue$;
create function tennis_vote_private.account_notice()
returns trigger language plpgsql security invoker set search_path='' as $account$
begin
 if tg_op='INSERT' then
  perform tennis_vote_private.queue_notice(new.user_id,'enrolled','once');
 elsif new.last_completed is distinct from old.last_completed then
  if new.last_completed is null and old.streak>0 then
   perform tennis_vote_private.queue_notice(new.user_id,'reset',old.last_completed::text);
  elsif new.last_completed is not null then
   if old.streak=29 and new.streak=0 then
    perform tennis_vote_private.queue_notice(new.user_id,'day30',new.last_completed::text);
   elsif old.cycle=6 and new.cycle=0 then
    perform tennis_vote_private.queue_notice(new.user_id,'day7',new.last_completed::text);
   elsif new.cycle in (2,4) then
    perform tennis_vote_private.queue_notice(new.user_id,'day'||new.cycle::text,new.last_completed::text);
   end if;
  end if;
 end if;
 return new;
end $account$;
create trigger tennis_vote_account_notice_v1 after insert or update on public.tennis_vote_accounts_v1
 for each row execute function tennis_vote_private.account_notice();
create function tennis_vote_private.award_notice()
returns trigger language plpgsql security invoker set search_path='' as $award$
begin
 if tg_op='INSERT' then
  -- The activation trigger may already have updated the row. Read its final state.
  if exists(select 1 from public.tennis_vote_premium_awards_v1 a where a.user_id=new.user_id and a.earned_on=new.earned_on and a.active_since is null and a.finished_at is null) then
   perform tennis_vote_private.queue_notice(new.user_id,'premium_queued',new.earned_on::text);
  end if;
 elsif new.active_since is not null and old.active_since is distinct from new.active_since then
  perform tennis_vote_private.queue_notice(new.user_id,'premium_active',new.earned_on::text||':'||new.active_since::text);
 end if;
 return new;
end $award$;
-- Alphabetically after tennis_vote_award_activate_v1.
create trigger tennis_vote_award_notice_v1 after insert or update on public.tennis_vote_premium_awards_v1
 for each row execute function tennis_vote_private.award_notice();

create function public.tennis_vote_flush_notices_v1(p_limit integer default 200)
returns jsonb language plpgsql security invoker set search_path='' as $flush$
declare n public.tennis_vote_notice_outbox_v1%rowtype; c public.tennis_vote_notice_copy_v1%rowtype;
 lang text; v_player uuid; delivered integer:=0; failed integer:=0;
begin
 for n in select * from public.tennis_vote_notice_outbox_v1
   where delivered_at is null and next_attempt_at<=now()
   order by next_attempt_at,created_at,user_id,event_key
   limit greatest(1,least(coalesce(p_limit,200),500)) for update skip locked
 loop
  begin
   -- Do not deliver a stale reminder after a completed day or a suspension.
   if n.code='reminder' and not exists(select 1 from public.tennis_vote_accounts_v1 a
     where a.user_id=n.user_id and not a.suspended and a.streak>0
     and a.last_completed=(now() at time zone 'UTC')::date-1
     and n.event_key='tennis-vote:v1:reminder:'||(now() at time zone 'UTC')::date::text) then
    update public.tennis_vote_notice_outbox_v1 set delivered_at=now(),last_error=null where user_id=n.user_id and event_key=n.event_key;
    delivered:=delivered+1;
    continue;
   end if;
   select locale into lang from public.user_language_preferences where user_id=n.user_id;
   select * into c from public.tennis_vote_notice_copy_v1 where code=n.code and locale=coalesce(lang,'en');
   if not found then select * into strict c from public.tennis_vote_notice_copy_v1 where code=n.code and locale='en'; end if;
   select id into v_player from public.players where owner_user_id=n.user_id and player_type='human' order by id limit 1;
   perform public.emit_notification_v1(n.user_id,v_player,'community.vote.'||n.code,c.title,c.message,'/game/overview','{}'::jsonb,n.event_key);
   -- Null can mean opted out or already delivered; never retry either case.
   update public.tennis_vote_notice_outbox_v1 set delivered_at=now(),last_error=null where user_id=n.user_id and event_key=n.event_key;
   delivered:=delivered+1;
  exception when others then
   update public.tennis_vote_notice_outbox_v1 set attempts=attempts+1,last_error=sqlstate,
    next_attempt_at=now()+make_interval(mins=>least(1440,15*(attempts+1)))
    where user_id=n.user_id and event_key=n.event_key;
   failed:=failed+1;
  end;
 end loop;
 return jsonb_build_object('delivered',delivered,'failed',failed);
end $flush$;

-- No client call: a verified server admin endpoint supplies the authenticated actor.
create function public.tennis_vote_set_suspension_v1(p_actor uuid,p_user uuid,p_suspended boolean,p_reason text)
returns boolean language plpgsql security invoker set search_path='' as $admin$
declare v_audit uuid;
begin
 if not exists(select 1 from public.app_admins where user_id=p_actor and role='admin' and is_active) then
  raise exception 'Administrator required' using errcode='42501';
 end if;
 if p_suspended is null or length(btrim(coalesce(p_reason,''))) not between 3 and 1000 then raise exception 'Reason required';end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 update public.tennis_vote_accounts_v1 set suspended=p_suspended where user_id=p_user and suspended is distinct from p_suspended;
 if not found then return false; end if;
 -- Preserve all earned rewards and counters; stale streaks reset normally.
 delete from public.tennis_vote_intents_v1 where user_id=p_user and claimed_at is null;
 insert into public.tennis_vote_admin_audit_v1(actor_id,user_id,suspended,reason)
 values(p_actor,p_user,p_suspended,btrim(p_reason)) returning id into v_audit;
 perform tennis_vote_private.queue_notice(p_user,case when p_suspended then 'suspended' else 'restored' end,v_audit::text);
 return true;
end $admin$;

create function public.tennis_vote_maintenance_v1(p_limit integer default 200)
returns jsonb language plpgsql security invoker set search_path='' as $maint$
declare u uuid; d date:=(clock_timestamp() at time zone 'UTC')::date;
 lim integer:=greatest(1,least(coalesce(p_limit,200),500)); reset_count integer:=0; reminder_count integer:=0;
 premium_count integer; notice_result jsonb; n integer;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-maintenance-v1',0)) then return jsonb_build_object('status','busy');end if;
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if exists(select 1 from public.tennis_vote_rollout_v1 where enabled)
 and (select count(*) from public.tennis_vote_providers_v1 where required)=6
 and not exists(select 1 from public.tennis_vote_providers_v1 where required and not enabled) then
  for u in select user_id from public.tennis_vote_accounts_v1 where not suspended and last_completed<d-1 order by last_completed,user_id limit lim
  loop
   if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
    update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
    where user_id=u and not suspended and last_completed<d-1;
    get diagnostics n=row_count; reset_count:=reset_count+n;
   end if;
  end loop;
  if extract(hour from clock_timestamp() at time zone 'UTC')>=21 then
   for u in select a.user_id from public.tennis_vote_accounts_v1 a where not a.suspended and a.streak>0 and a.last_completed=d-1
    and not exists(select 1 from public.tennis_vote_notice_outbox_v1 o where o.user_id=a.user_id and o.event_key='tennis-vote:v1:reminder:'||d::text)
    order by a.user_id limit lim
   loop
    if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
     if exists(select 1 from public.tennis_vote_accounts_v1 where user_id=u and not suspended and streak>0 and last_completed=d-1) then
      perform tennis_vote_private.queue_notice(u,'reminder',d::text); reminder_count:=reminder_count+1;
     end if;
    end if;
   end loop;
  end if;
 end if;
 -- Earned Premium and committed notifications continue even when new votes are disabled.
 premium_count:=public.tennis_vote_premium_maintenance_v1(lim);
 notice_result:=public.tennis_vote_flush_notices_v1(lim);
 return jsonb_build_object('status','ok','reset',reset_count,'reminders',reminder_count,'premium',premium_count,'notices',notice_result);
end $maint$;
revoke all on function tennis_vote_private.queue_notice(uuid,text,text),tennis_vote_private.account_notice(),tennis_vote_private.award_notice(),public.tennis_vote_flush_notices_v1(integer),public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text),public.tennis_vote_maintenance_v1(integer) from public,anon,authenticated;
grant execute on function tennis_vote_private.queue_notice(uuid,text,text),tennis_vote_private.account_notice(),tennis_vote_private.award_notice(),public.tennis_vote_flush_notices_v1(integer),public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text),public.tennis_vote_maintenance_v1(integer) to service_role;
