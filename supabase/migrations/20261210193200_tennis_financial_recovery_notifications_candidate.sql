-- Candidate: advance warnings and critical email outbox. No email worker is deployed or scheduled here.
INSERT INTO public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
VALUES ('finance.recovery.upcoming_shortfall','finance','Upcoming financial shortfall','Mandatory financial recovery information','upcoming_shortfall','Financial recovery event','database','financial_recovery_v1','Upcoming financial shortfall','Within three game days, known mandatory payments total ${{required}}, but your available balance is ${{balance}}. Review your finances.','/game/finance','warning',true,false,false,false,true),
 ('finance.recovery.obligation_paid','finance','Outstanding payment settled','Mandatory financial recovery information','obligation_paid','Financial recovery event','database','financial_recovery_v1','Outstanding payment settled','A previously unpaid mandatory expense of ${{amount}} has been settled.','/game/finance','success',true,false,false,false,true),
 ('finance.recovery.salary_paid','finance','Outstanding staff salary paid','Mandatory financial recovery information','salary_paid','Financial recovery event','database','financial_recovery_v1','Outstanding staff salary paid','A previously unpaid staff salary of ${{amount}} has been settled.','/game/finance','success',true,false,false,false,true)
ON CONFLICT(code) DO NOTHING;
UPDATE public.notification_catalog SET default_email=true WHERE code IN ('finance.recovery.loan_final','finance.recovery.bankruptcy','finance.recovery.liquidation');

CREATE OR REPLACE FUNCTION private.tennis_recovery_warn_upcoming_v1(p_player uuid,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_required bigint; v_earliest integer; v_next_loan bigint:=0; v_next_loan_day integer; v_rent bigint:=0; v_rent_day integer; v_tax bigint:=0; v_tax_day integer; v_last integer; v_loan record; v_gd record;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN false; END IF;
 SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
 IF v_balance IS NULL THEN RETURN false; END IF;
 SELECT last_repayment_day INTO v_last FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player;
 SELECT * INTO v_loan FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND status='active' ORDER BY loan_no LIMIT 1;
 IF FOUND THEN
   v_next_loan_day:=greatest(v_loan.issued_day+(v_loan.installments_paid+1)*7,coalesce(v_loan.last_installment_day+7,v_loan.issued_day+7),coalesce(v_last+7,v_loan.issued_day+7));
   IF v_next_loan_day>p_day AND v_next_loan_day<=p_day+3 THEN v_next_loan:=2500; END IF;
 END IF;
 SELECT min(x.d) INTO v_rent_day FROM generate_series(p_day+1,p_day+3) x(d) CROSS JOIN LATERAL public.absolute_game_day_v1(x.d) gd WHERE gd.day=1;
 IF v_rent_day IS NOT NULL THEN
   SELECT monthly_rent INTO v_rent FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player AND renting_since_day IS NOT NULL;
   v_rent:=coalesce(v_rent,0);
   SELECT * INTO v_gd FROM public.absolute_game_day_v1(p_day);
   SELECT round(coalesce(sum(t.amount),0)*coalesce((SELECT tax_rate FROM public.career_tax_settings WHERE id=1),0))::bigint INTO v_tax
   FROM public.career_finance_transactions t WHERE t.player_id=p_player AND t.season=v_gd.season AND t.month=v_gd.month AND t.amount>0 AND t.is_taxable;
   v_tax_day:=v_rent_day;
 END IF;
 SELECT coalesce(sum(x.amount),0),min(x.due_day) INTO v_required,v_earliest FROM (
   SELECT pc.weekly_salary::bigint amount,d.due_day FROM public.player_staff_contracts pc
   CROSS JOIN LATERAL generate_series(pc.start_absolute_day+6,least(pc.end_absolute_day,p_day+3),7) d(due_day)
   WHERE pc.player_id=p_player AND pc.status='active' AND d.due_day>p_day
   UNION ALL SELECT estimated_cost::bigint,departure_absolute_day FROM public.player_travel_legs WHERE player_id=p_player AND status='planned' AND departure_absolute_day BETWEEN p_day+1 AND p_day+3 AND coalesce(estimated_cost,0)>0 AND coalesce(purpose,'')<>'training_camp' AND coalesce(source_location_type,'')<>'training_camp'
   UNION ALL SELECT v_next_loan,v_next_loan_day WHERE v_next_loan>0
   UNION ALL SELECT v_rent,v_rent_day WHERE v_rent>0
   UNION ALL SELECT v_tax,v_tax_day WHERE v_tax>0
 ) x;
 IF v_required<=v_balance OR v_earliest IS NULL THEN RETURN false; END IF;
 PERFORM private.tennis_recovery_notify_v1(p_player,'upcoming_shortfall','upcoming:'||v_earliest,jsonb_build_object('required',v_required,'balance',v_balance,'first_due_day',v_earliest));
 RETURN true;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_warn_upcoming_v1(uuid,integer) FROM PUBLIC,anon,authenticated;

DO $adapt$
DECLARE v_def text;
BEGIN
 v_def:=pg_get_functiondef('private.tennis_recovery_process_player_v1(uuid,integer)'::regprocedure);
 IF strpos(v_def,'IF v_balance<2500 THEN')=0 THEN RAISE EXCEPTION 'Recovery warning anchor changed'; END IF;
 v_def:=replace(v_def,'IF v_balance<2500 THEN','PERFORM private.tennis_recovery_warn_upcoming_v1(p_player,p_day);'||chr(10)||' IF v_balance<2500 THEN');
 EXECUTE v_def;
 v_def:=pg_get_functiondef('private.tennis_recovery_settle_obligations_v1(uuid,integer)'::regprocedure);
 IF strpos(v_def,'''debt_recovery'',''obligation-paid:''')=0 THEN RAISE EXCEPTION 'Obligation notification anchor changed'; END IF;
 v_def:=replace(v_def,'''debt_recovery'',''obligation-paid:''','''obligation_paid'',''obligation-paid:''');
 EXECUTE v_def;
 v_def:=pg_get_functiondef('public.process_staff_weekly_salary_events_v1()'::regprocedure);
 IF strpos(v_def,'v_fin:=public.post_career_finance_transaction_v1')=0 OR strpos(v_def,'GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;'||chr(10)||'  END LOOP;')=0 THEN RAISE EXCEPTION 'Salary notification anchor changed'; END IF;
 v_def:=replace(v_def,'GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;'||chr(10)||'  END LOOP;',
 'GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;'||chr(10)||'    IF v_rows>0 AND v_abs>c.due_day AND (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN'||chr(10)||'      PERFORM private.tennis_recovery_notify_v1(c.player_id,''salary_paid'',''salary-paid:''||v_key,jsonb_build_object(''amount'',c.weekly_salary));'||chr(10)||'    END IF;'||chr(10)||'  END LOOP;');
 EXECUTE v_def;
END $adapt$;

CREATE TABLE IF NOT EXISTS private.tennis_recovery_email_templates_v1 (
 locale text NOT NULL CHECK(locale IN ('en','de','es','fr','it','sr','ru','pt')),
 event text NOT NULL CHECK(event IN ('loan_final','bankruptcy','liquidation')),
 subject text NOT NULL, message text NOT NULL, PRIMARY KEY(locale,event)
);
INSERT INTO private.tennis_recovery_email_templates_v1(locale,event,subject,message)
VALUES
 ('en','loan_final','Final emergency loan','You received your third and final $10,000 loan. Repay $12,500 in five weekly installments. Further uncovered obligations may trigger bankruptcy.'),
 ('en','bankruptcy','Bankruptcy declared','Your mandatory obligations could no longer be covered after three emergency loans. Your career continues.'),
 ('en','liquidation','Assets liquidated','{{asset_count}} assets sold for ${{proceeds}} at 80% of market value. Debt settled: ${{settled}}; remaining loan debt: ${{remaining_debt}}.'),
 ('de','loan_final','Letzter Notkredit','Du erhältst den dritten und letzten Notkredit über 10.000 $. Tilgung: 12.500 $ in fünf Wochenraten. Weitere ungedeckte Zahlungen können zur Insolvenz führen.'),
 ('de','bankruptcy','Insolvenz erklärt','Deine Pflichtzahlungen konnten nach drei Notkrediten nicht mehr gedeckt werden. Deine Karriere läuft weiter.'),
 ('de','liquidation','Vermögen liquidiert','{{asset_count}} Vermögenswerte zu 80 % des Marktwerts verkauft: ${{proceeds}}. Getilgt: ${{settled}}; restliche Kreditschulden: ${{remaining_debt}}.'),
 ('es','loan_final','Último préstamo de emergencia','Recibiste el tercer y último préstamo de 10.000 $. Devuelve 12.500 $ en cinco cuotas semanales. Otros pagos sin cubrir pueden provocar la quiebra.'),
 ('es','bankruptcy','Quiebra declarada','Tras tres préstamos de emergencia ya no puedes cubrir tus obligaciones. Tu carrera continúa.'),
 ('es','liquidation','Bienes liquidados','{{asset_count}} bienes vendidos por ${{proceeds}} al 80 % del valor de mercado. Deuda pagada: ${{settled}}; deuda de préstamos restante: ${{remaining_debt}}.'),
 ('fr','loan_final','Dernier prêt d’urgence','Tu reçois le troisième et dernier prêt de 10 000 $. Rembourse 12 500 $ en cinq échéances hebdomadaires. Un autre impayé peut entraîner une faillite.'),
 ('fr','bankruptcy','Faillite déclarée','Après trois prêts, tu ne peux plus couvrir tes obligations. Ta carrière continue.'),
 ('fr','liquidation','Biens liquidés','{{asset_count}} biens vendus pour ${{proceeds}} à 80 % de leur valeur. Dette réglée : ${{settled}} ; dette de prêts restante : ${{remaining_debt}}.'),
 ('it','loan_final','Ultimo prestito di emergenza','Hai ricevuto il terzo e ultimo prestito di 10.000 $. Rimborsa 12.500 $ in cinque rate settimanali. Ulteriori obblighi scoperti possono causare il fallimento.'),
 ('it','bankruptcy','Fallimento dichiarato','Dopo tre prestiti non puoi più coprire i tuoi obblighi. La tua carriera continua.'),
 ('it','liquidation','Beni liquidati','{{asset_count}} beni venduti per ${{proceeds}} all’80% del valore di mercato. Debito estinto: ${{settled}}; debito prestiti residuo: ${{remaining_debt}}.'),
 ('sr','loan_final','Poslednji hitni kredit','Dobio si treći i poslednji kredit od 10.000 $. Vrati 12.500 $ u pet nedeljnih rata. Sledeće nepokrivene obaveze mogu izazvati bankrot.'),
 ('sr','bankruptcy','Proglašen bankrot','Posle tri hitna kredita više ne možeš pokriti obaveze. Tvoja karijera se nastavlja.'),
 ('sr','liquidation','Imovina likvidirana','{{asset_count}} stavki prodato za ${{proceeds}} po 80% tržišne vrednosti. Izmireno: ${{settled}}; preostali dug kredita: ${{remaining_debt}}.'),
 ('ru','loan_final','Последний экстренный кредит','Вы получили третий и последний кредит 10 000 $. Верните 12 500 $ пятью еженедельными взносами. Новые непокрытые обязательства могут привести к банкротству.'),
 ('ru','bankruptcy','Объявлено банкротство','После трёх кредитов вы больше не можете покрывать обязательства. Ваша карьера продолжается.'),
 ('ru','liquidation','Имущество ликвидировано','Продано {{asset_count}} активов за ${{proceeds}} по 80% рыночной стоимости. Погашено: ${{settled}}; остаток долга по кредитам: ${{remaining_debt}}.'),
 ('pt','loan_final','Último empréstimo de emergência','Você recebeu o terceiro e último empréstimo de US$ 10.000. Devolva US$ 12.500 em cinco parcelas semanais. Novas obrigações descobertas podem provocar falência.'),
 ('pt','bankruptcy','Falência declarada','Após três empréstimos você não consegue mais cobrir suas obrigações. Sua carreira continua.'),
 ('pt','liquidation','Bens liquidados','{{asset_count}} bens vendidos por ${{proceeds}} a 80% do valor de mercado. Dívida quitada: ${{settled}}; dívida restante dos empréstimos: ${{remaining_debt}}.')
ON CONFLICT(locale,event) DO UPDATE SET subject=excluded.subject,message=excluded.message;
ALTER TABLE private.tennis_recovery_email_templates_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_recovery_email_templates_v1 FROM PUBLIC,anon,authenticated;
CREATE TABLE IF NOT EXISTS private.tennis_recovery_email_outbox_v1 (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 notification_id uuid NOT NULL UNIQUE REFERENCES public.user_notifications(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 recipient_email text NOT NULL,
 locale text NOT NULL, subject text NOT NULL, text_body text NOT NULL,
 status text NOT NULL DEFAULT 'queued' CHECK(status IN ('queued','sending','sent','failed','skipped','dead')),
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 5),
 next_attempt_at timestamptz NOT NULL DEFAULT now(),
 lease_token uuid, leased_until timestamptz, first_attempt_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), sent_at timestamptz,
 provider_message_id text, last_error_code text
);
ALTER TABLE private.tennis_recovery_email_outbox_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_recovery_email_outbox_v1 FROM PUBLIC,anon,authenticated;
CREATE INDEX IF NOT EXISTS tennis_recovery_email_due_v1 ON private.tennis_recovery_email_outbox_v1(next_attempt_at) WHERE status IN ('queued','failed','sending');

CREATE OR REPLACE FUNCTION private.tennis_recovery_email_render_v1(p_template text,p_payload jsonb)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path=''
AS $f$
DECLARE v_result text:=p_template; r record;
BEGIN
 FOR r IN SELECT key,value FROM jsonb_each_text(coalesce(p_payload,'{}')) LOOP
   v_result:=replace(v_result,'{{'||r.key||'}}',coalesce(r.value,''));
 END LOOP;
 IF v_result ~ '\{\{[a-zA-Z0-9_]+\}\}' THEN RAISE EXCEPTION 'Unresolved financial notification placeholder'; END IF;
 RETURN v_result;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_email_render_v1(text,jsonb) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION private.tennis_recovery_queue_email_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_email text; v_locale text; v_event text; v_template private.tennis_recovery_email_templates_v1%ROWTYPE;
BEGIN
 IF NEW.notification_code NOT IN ('finance.recovery.loan_final','finance.recovery.bankruptcy','finance.recovery.liquidation') OR NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN NEW; END IF;
 SELECT u.email,coalesce(l.locale,'en') INTO v_email,v_locale FROM auth.users u LEFT JOIN public.user_language_preferences l ON l.user_id=u.id
 WHERE u.id=NEW.user_id AND NOT u.is_anonymous AND u.email_confirmed_at IS NOT NULL AND nullif(btrim(u.email),'') IS NOT NULL;
 IF v_email IS NULL THEN RETURN NEW; END IF;
 v_event:=replace(NEW.notification_code,'finance.recovery.','');
 SELECT * INTO v_template FROM private.tennis_recovery_email_templates_v1 WHERE locale=v_locale AND event=v_event;
 IF NOT FOUND THEN SELECT * INTO STRICT v_template FROM private.tennis_recovery_email_templates_v1 WHERE locale='en' AND event=v_event; END IF;
 INSERT INTO private.tennis_recovery_email_outbox_v1(notification_id,user_id,recipient_email,locale,subject,text_body)
 VALUES(NEW.id,NEW.user_id,v_email,v_template.locale,private.tennis_recovery_email_render_v1(v_template.subject,NEW.payload),private.tennis_recovery_email_render_v1(v_template.message,NEW.payload)||chr(10)||chr(10)||'https://tennislegacygame.com/game/finance')
 ON CONFLICT(notification_id) DO NOTHING;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_queue_email_v1() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_tennis_recovery_queue_email_v1 ON public.user_notifications;
CREATE TRIGGER trg_tennis_recovery_queue_email_v1 AFTER INSERT ON public.user_notifications FOR EACH ROW EXECUTE FUNCTION private.tennis_recovery_queue_email_v1();

CREATE OR REPLACE FUNCTION public.claim_tennis_recovery_emails_v1(p_limit integer DEFAULT 10)
RETURNS TABLE(job_id uuid,lease_id uuid,recipient_email text,subject text,text_body text,attempt_no integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN; END IF;
 UPDATE private.tennis_recovery_email_outbox_v1 o SET status='skipped',last_error_code='recipient_unavailable',lease_token=NULL,leased_until=NULL
 WHERE (o.status IN ('queued','failed') OR o.status='sending' AND o.leased_until<now())
 AND NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=o.user_id AND NOT u.is_anonymous AND u.email_confirmed_at IS NOT NULL AND u.email=o.recipient_email);
 UPDATE private.tennis_recovery_email_outbox_v1 o SET status='dead',last_error_code='retry_limit',lease_token=NULL,leased_until=NULL
 WHERE (o.status IN ('queued','failed') OR o.status='sending' AND o.leased_until<now()) AND (o.attempts>=5 OR o.first_attempt_at<now()-interval '20 hours');
 RETURN QUERY WITH candidates AS (
   SELECT o.id FROM private.tennis_recovery_email_outbox_v1 o
   WHERE ((o.status IN ('queued','failed') AND o.next_attempt_at<=now()) OR (o.status='sending' AND o.leased_until<now())) AND o.attempts<5
     AND EXISTS(SELECT 1 FROM auth.users u WHERE u.id=o.user_id AND NOT u.is_anonymous AND u.email_confirmed_at IS NOT NULL AND u.email=o.recipient_email)
   ORDER BY o.created_at,o.id LIMIT greatest(1,least(coalesce(p_limit,10),20)) FOR UPDATE OF o SKIP LOCKED
 ), leased AS (
   UPDATE private.tennis_recovery_email_outbox_v1 o SET status='sending',lease_token=gen_random_uuid(),leased_until=now()+interval '10 minutes',attempts=o.attempts+1,first_attempt_at=coalesce(o.first_attempt_at,now())
   FROM candidates c WHERE o.id=c.id RETURNING o.id,o.lease_token,o.recipient_email,o.subject,o.text_body,o.attempts
 ) SELECT l.id,l.lease_token,l.recipient_email,l.subject,l.text_body,l.attempts FROM leased l;
END $f$;
REVOKE ALL ON FUNCTION public.claim_tennis_recovery_emails_v1(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_tennis_recovery_emails_v1(integer) TO service_role;

CREATE OR REPLACE FUNCTION public.finish_tennis_recovery_email_v1(p_job_id uuid,p_lease_id uuid,p_sent boolean,p_provider_id text DEFAULT NULL,p_error_code text DEFAULT NULL)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
BEGIN
 UPDATE private.tennis_recovery_email_outbox_v1 o SET status=CASE WHEN p_sent THEN 'sent' WHEN o.attempts>=5 THEN 'dead' ELSE 'failed' END,
   sent_at=CASE WHEN p_sent THEN now() ELSE NULL END,provider_message_id=CASE WHEN p_sent THEN left(p_provider_id,256) ELSE NULL END,
   last_error_code=CASE WHEN p_sent THEN NULL ELSE left(coalesce(p_error_code,'delivery_failed'),100) END,
   next_attempt_at=now()+make_interval(mins=>least(60,5*o.attempts)),lease_token=NULL,leased_until=NULL
 WHERE o.id=p_job_id AND o.lease_token=p_lease_id AND o.status='sending';
 RETURN FOUND;
END $f$;
REVOKE ALL ON FUNCTION public.finish_tennis_recovery_email_v1(uuid,uuid,boolean,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.finish_tennis_recovery_email_v1(uuid,uuid,boolean,text,text) TO service_role;

-- Intentionally no cron scheduling, credential creation, or external send in this migration.
