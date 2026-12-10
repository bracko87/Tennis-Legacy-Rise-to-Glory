-- First-loan-only pilot. Global activation remains false. No liquidation or other expense adapters installed.
-- Financial Recovery V1 candidate. Disabled by default; enable only in isolated test DB.
CREATE TABLE IF NOT EXISTS private.tennis_financial_recovery_control_v1 (
  id boolean PRIMARY KEY DEFAULT true CHECK(id), enabled boolean NOT NULL DEFAULT false
);
INSERT INTO private.tennis_financial_recovery_control_v1(id,enabled) VALUES(true,false) ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS private.tennis_financial_recovery_state_v1 (
  player_id uuid PRIMARY KEY REFERENCES public.players(id) ON DELETE CASCADE,
  bankruptcy_day integer, renting_since_day integer, monthly_rent bigint NOT NULL DEFAULT 0 CHECK(monthly_rent>=0),
  residual_debt bigint NOT NULL DEFAULT 0 CHECK(residual_debt>=0),
  last_repayment_day integer, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS private.tennis_emergency_loans_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  loan_no smallint NOT NULL CHECK(loan_no BETWEEN 1 AND 3),
  issued_day integer NOT NULL,
  obligation_key text NOT NULL,
  principal_remaining bigint NOT NULL DEFAULT 10000 CHECK(principal_remaining BETWEEN 0 AND 10000),
  interest_remaining bigint NOT NULL DEFAULT 2500 CHECK(interest_remaining BETWEEN 0 AND 2500),
  installments_paid smallint NOT NULL DEFAULT 0 CHECK(installments_paid BETWEEN 0 AND 5),
  last_installment_day integer,
  status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','repaid','liquidated')),
  PRIMARY KEY(player_id,loan_no),
  UNIQUE(player_id,obligation_key,issued_day)
);
CREATE TABLE IF NOT EXISTS private.tennis_recovery_rent_periods_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  due_day integer NOT NULL, amount bigint NOT NULL CHECK(amount>0), status text NOT NULL CHECK(status IN ('pending','posted')),
  PRIMARY KEY(player_id,due_day)
);
CREATE TABLE IF NOT EXISTS private.tennis_recovery_debt_claims_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  claim_key text NOT NULL, amount bigint NOT NULL CHECK(amount>0), remaining bigint NOT NULL CHECK(remaining>=0 AND remaining<=amount),
  created_day integer NOT NULL, PRIMARY KEY(player_id,claim_key)
);
ALTER TABLE private.tennis_financial_recovery_control_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_financial_recovery_state_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_emergency_loans_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_recovery_rent_periods_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_recovery_debt_claims_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_financial_recovery_control_v1,private.tennis_financial_recovery_state_v1,private.tennis_emergency_loans_v1,private.tennis_recovery_rent_periods_v1,private.tennis_recovery_debt_claims_v1 FROM PUBLIC,anon,authenticated;

-- Dedicated non-taxable cash-flow category. Taxable prizes/sponsorship remain unchanged.
INSERT INTO public.career_taxable_categories(category,label,is_active)
VALUES('financial_recovery','Financial recovery',false) ON CONFLICT(category) DO UPDATE SET is_active=false;
DO $ddl$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.career_finance_transactions'::regclass AND conname='tennis_recovery_non_taxable_v1') THEN
   ALTER TABLE public.career_finance_transactions ADD CONSTRAINT tennis_recovery_non_taxable_v1 CHECK(category<>'financial_recovery' OR NOT is_taxable);
 END IF;
END $ddl$;

INSERT INTO public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
SELECT 'finance.recovery.'||x.event,'finance',x.title,'Mandatory financial recovery information',x.event,'Financial recovery event','database','financial_recovery_v1',x.title,x.body,'/game/finance',x.severity,true,false,false,false,true
FROM (VALUES
 ('low_balance','Low balance','Your cash balance is low. Review upcoming expenses.','warning'),
 ('insufficient','Insufficient funds','A mandatory payment could not be covered. Review your finances.','warning'),
 ('loan_issued','Emergency loan issued','An emergency loan of $10,000 was issued. Total repayment: $12,500 in five weekly installments.','warning'),
 ('loan_final','Final emergency loan','Your third and final emergency loan has been issued. Further insufficient funds may cause bankruptcy.','error'),
 ('repayment','Emergency loan repayment','A weekly installment has been deducted.','info'),
 ('missed_repayment','Missed emergency loan repayment','A weekly installment remains unpaid.','warning'),
 ('loan_repaid','Emergency loan repaid','Your emergency loan has been fully repaid.','success'),
 ('bankruptcy','Bankruptcy declared','Your financial obligations could no longer be covered after three emergency loans.','error'),
 ('liquidation','Assets liquidated','Private assets were liquidated at 80% of market value to settle debt.','warning'),
 ('rental','Rental accommodation','You now live in a rented apartment. Monthly rent applies until you buy a home.','warning'),
 ('rent','Monthly rent paid','Your monthly rent has been deducted.','info'),
 ('rent_ended','Owned accommodation','You have purchased a home. Rental charges have ended.','success'),
 ('debt_recovery','Debt repayment','Outstanding bankruptcy debt was repaid from available funds.','info'),
 ('debt_cleared','Debt settled','All remaining bankruptcy debt has been settled.','success')
) x(event,title,body,severity)
ON CONFLICT(code) DO NOTHING;

CREATE OR REPLACE FUNCTION private.tennis_recovery_notify_v1(p_player uuid,p_event text,p_key text,p_payload jsonb DEFAULT '{}'::jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_user uuid; v_title text; v_message text;
BEGIN
 SELECT owner_user_id INTO v_user FROM public.players WHERE id=p_player AND player_type='human';
 IF v_user IS NULL THEN RETURN; END IF;
 SELECT title_template,message_template INTO STRICT v_title,v_message FROM public.notification_catalog WHERE code='finance.recovery.'||p_event AND is_active;
 PERFORM public.emit_notification_v1(v_user,p_player,'finance.recovery.'||p_event,v_title,v_message,'/game/finance',p_payload,'financial-recovery:'||p_player||':'||p_key);
END $f$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_post_v1(p_player uuid,p_amount bigint,p_code text,p_key text,p_day integer,p_payload jsonb DEFAULT '{}'::jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_tx jsonb;
BEGIN
 IF p_code NOT IN ('emergency_loan_issued','emergency_loan_repayment','emergency_loan_interest','bankruptcy_property_sale','bankruptcy_vehicle_sale','bankruptcy_asset_sale','bankruptcy_investment_sale','bankruptcy_debt_settlement','bankruptcy_salary_settlement','bankruptcy_debt_recovery','monthly_apartment_rent') THEN RAISE EXCEPTION 'Invalid financial recovery transaction code'; END IF;
 v_tx:=public.post_career_finance_transaction_v1(p_player,p_amount,'financial_recovery',p_code,p_code,'financial_recovery',p_key,'financial-recovery:'||p_key,coalesce(p_payload,'{}')||jsonb_build_object('taxable',false,'transaction_code',upper(p_code)),true,p_day);
 RETURN (v_tx->>'transaction_id')::uuid;
END $f$;


CREATE TABLE private.tennis_recovery_pilot_v1 (
 player_id uuid PRIMARY KEY REFERENCES public.players(id) ON DELETE CASCADE,
 singleton boolean NOT NULL DEFAULT true UNIQUE CHECK(singleton),
 enabled boolean NOT NULL DEFAULT true, authorized_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE private.tennis_recovery_pilot_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_recovery_pilot_v1 FROM PUBLIC,anon,authenticated;
CREATE TABLE private.tennis_recovery_pilot_templates_v1(
 locale text NOT NULL,event text NOT NULL,title text NOT NULL,message text NOT NULL,PRIMARY KEY(locale,event)
);
INSERT INTO private.tennis_recovery_pilot_templates_v1 VALUES
('en','insufficient','Insufficient funds','A mandatory payment of ${{required}} cannot be covered with your available ${{balance}}. Review your finances.'),
('en','loan_issued','Emergency loan {{loan_no}} of 3 issued','You received $10,000. Total repayment: $12,500, in five weekly installments of $2,500. Remaining loans: {{remaining}}.'),
('en','repayment','Emergency loan repayment','Loan {{loan_no}}: ${{amount}} paid. Remaining debt: ${{remaining_debt}}.'),
('en','missed_repayment','Missed repayment','Loan {{loan_no}}: an installment of ${{amount}} remains unpaid.'),
('en','loan_repaid','Emergency loan repaid','Loan {{loan_no}} has been fully repaid.'),
('de','insufficient','Unzureichendes Guthaben','Eine Pflichtzahlung von ${{required}} ist mit ${{balance}} nicht gedeckt. Prüfe deine Finanzen.'),
('de','loan_issued','Notkredit {{loan_no}} von 3 gewährt','Du erhältst 10.000 $. Rückzahlung: 12.500 $ in fünf Wochenraten zu 2.500 $. Verbleibende Kredite: {{remaining}}.'),
('de','repayment','Notkreditrate bezahlt','Kredit {{loan_no}}: ${{amount}} bezahlt. Restschuld: ${{remaining_debt}}.'),
('de','missed_repayment','Rate nicht bezahlt','Kredit {{loan_no}}: Eine Rate über ${{amount}} bleibt offen.'),
('de','loan_repaid','Notkredit getilgt','Kredit {{loan_no}} wurde vollständig getilgt.'),
('es','insufficient','Fondos insuficientes','No puedes cubrir un pago obligatorio de ${{required}} con ${{balance}}. Revisa tus finanzas.'),
('es','loan_issued','Préstamo de emergencia {{loan_no}} de 3','Recibiste 10.000 $. Debes devolver 12.500 $ en cinco cuotas semanales de 2.500 $. Préstamos restantes: {{remaining}}.'),
('es','repayment','Cuota del préstamo pagada','Préstamo {{loan_no}}: pagados ${{amount}}. Deuda restante: ${{remaining_debt}}.'),
('es','missed_repayment','Cuota impagada','Préstamo {{loan_no}}: queda pendiente una cuota de ${{amount}}.'),
('es','loan_repaid','Préstamo pagado','El préstamo {{loan_no}} está totalmente pagado.'),
('fr','insufficient','Fonds insuffisants','Un paiement obligatoire de ${{required}} ne peut être couvert avec ${{balance}}. Vérifie tes finances.'),
('fr','loan_issued','Prêt d’urgence {{loan_no}} sur 3 accordé','Tu reçois 10 000 $. Remboursement : 12 500 $ en cinq échéances hebdomadaires de 2 500 $. Prêts restants : {{remaining}}.'),
('fr','repayment','Échéance du prêt réglée','Prêt {{loan_no}} : ${{amount}} réglés. Dette restante : ${{remaining_debt}}.'),
('fr','missed_repayment','Échéance impayée','Prêt {{loan_no}} : une échéance de ${{amount}} reste impayée.'),
('fr','loan_repaid','Prêt remboursé','Le prêt {{loan_no}} est intégralement remboursé.'),
('it','insufficient','Fondi insufficienti','Un pagamento obbligatorio di ${{required}} non è coperto dai tuoi ${{balance}}. Controlla le finanze.'),
('it','loan_issued','Prestito di emergenza {{loan_no}} di 3 concesso','Hai ricevuto 10.000 $. Rimborso: 12.500 $ in cinque rate settimanali da 2.500 $. Prestiti rimanenti: {{remaining}}.'),
('it','repayment','Rata pagata','Prestito {{loan_no}}: pagati ${{amount}}. Debito residuo: ${{remaining_debt}}.'),
('it','missed_repayment','Rata non pagata','Prestito {{loan_no}}: una rata di ${{amount}} resta insoluta.'),
('it','loan_repaid','Prestito rimborsato','Il prestito {{loan_no}} è stato rimborsato interamente.'),
('sr','insufficient','Nedovoljno sredstava','Obavezno plaćanje od ${{required}} ne možeš pokriti sa ${{balance}}. Proveri finansije.'),
('sr','loan_issued','Odobren hitni kredit {{loan_no}} od 3','Dobio si 10.000 $. Otplata: 12.500 $ u pet nedeljnih rata po 2.500 $. Preostali krediti: {{remaining}}.'),
('sr','repayment','Rata kredita plaćena','Kredit {{loan_no}}: plaćeno ${{amount}}. Preostali dug: ${{remaining_debt}}.'),
('sr','missed_repayment','Rata nije plaćena','Kredit {{loan_no}}: rata od ${{amount}} nije plaćena.'),
('sr','loan_repaid','Kredit otplaćen','Kredit {{loan_no}} je potpuno otplaćen.'),
('ru','insufficient','Недостаточно средств','Обязательный платёж ${{required}} не покрывается балансом ${{balance}}. Проверьте финансы.'),
('ru','loan_issued','Выдан экстренный кредит {{loan_no}} из 3','Вы получили 10 000 $. Возврат: 12 500 $ пятью еженедельными взносами по 2 500 $. Осталось кредитов: {{remaining}}.'),
('ru','repayment','Взнос по кредиту оплачен','Кредит {{loan_no}}: оплачено ${{amount}}. Остаток долга: ${{remaining_debt}}.'),
('ru','missed_repayment','Просроченный взнос','Кредит {{loan_no}}: взнос ${{amount}} остаётся неоплаченным.'),
('ru','loan_repaid','Кредит погашен','Кредит {{loan_no}} полностью погашен.'),
('pt','insufficient','Fundos insuficientes','Um pagamento obrigatório de ${{required}} não pode ser coberto com ${{balance}}. Verifique suas finanças.'),
('pt','loan_issued','Empréstimo de emergência {{loan_no}} de 3 concedido','Você recebeu US$ 10.000. Devolução: US$ 12.500 em cinco parcelas semanais de US$ 2.500. Empréstimos restantes: {{remaining}}.'),
('pt','repayment','Parcela paga','Empréstimo {{loan_no}}: ${{amount}} pagos. Dívida restante: ${{remaining_debt}}.'),
('pt','missed_repayment','Parcela não paga','Empréstimo {{loan_no}}: uma parcela de ${{amount}} está pendente.'),
('pt','loan_repaid','Empréstimo quitado','O empréstimo {{loan_no}} foi integralmente quitado.');
ALTER TABLE private.tennis_recovery_pilot_templates_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_recovery_pilot_templates_v1 FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION private.tennis_recovery_pilot_notify_v1(p_player uuid,p_event text,p_key text,p_payload jsonb DEFAULT '{}')
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_user uuid; v_locale text; v_title text; v_message text; r record;
BEGIN
 SELECT p.owner_user_id,coalesce(l.locale,'en') INTO v_user,v_locale FROM public.players p LEFT JOIN public.user_language_preferences l ON l.user_id=p.owner_user_id WHERE p.id=p_player AND p.player_type='human';
 IF v_user IS NULL THEN RAISE EXCEPTION 'Pilot owner missing'; END IF;
 SELECT title,message INTO v_title,v_message FROM private.tennis_recovery_pilot_templates_v1 WHERE locale=v_locale AND event=p_event;
 IF NOT FOUND THEN SELECT title,message INTO STRICT v_title,v_message FROM private.tennis_recovery_pilot_templates_v1 WHERE locale='en' AND event=p_event; END IF;
 FOR r IN SELECT key,value FROM jsonb_each_text(p_payload) LOOP
   v_title:=replace(v_title,'{{'||r.key||'}}',coalesce(r.value,''));
   v_message:=replace(v_message,'{{'||r.key||'}}',coalesce(r.value,''));
 END LOOP;
 IF v_title ~ '\{\{[a-zA-Z0-9_]+\}\}' OR v_message ~ '\{\{[a-zA-Z0-9_]+\}\}' THEN RAISE EXCEPTION 'Pilot notification placeholder missing'; END IF;
 PERFORM public.emit_notification_v1(v_user,p_player,'finance.recovery.'||p_event,v_title,v_message,'/game/finance',p_payload,'financial-recovery:'||p_player||':'||p_key);
END $f$;
CREATE OR REPLACE FUNCTION private.tennis_recovery_pilot_issue_v1(p_player uuid,p_required bigint,p_key text,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_n integer; v_state private.tennis_financial_recovery_state_v1%ROWTYPE;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM private.tennis_recovery_pilot_v1 WHERE player_id=p_player AND enabled) OR (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN false; END IF;
 IF p_required<=0 OR p_key IS NULL OR btrim(p_key)='' THEN RAISE EXCEPTION 'Invalid recovery obligation'; END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF v_balance>=p_required THEN RETURN true; END IF;
 INSERT INTO private.tennis_financial_recovery_state_v1(player_id) VALUES(p_player) ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF v_state.bankruptcy_day IS NOT NULL THEN RETURN false; END IF;
 SELECT count(*) INTO v_n FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 PERFORM private.tennis_recovery_pilot_notify_v1(p_player,'insufficient','insufficient:'||p_key,jsonb_build_object('required',p_required,'balance',v_balance));
 IF v_n>=1 OR EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND obligation_key=p_key AND issued_day=p_day) THEN RETURN false; END IF;
 v_n:=v_n+1;
 INSERT INTO private.tennis_emergency_loans_v1(player_id,loan_no,issued_day,obligation_key) VALUES(p_player,v_n,p_day,p_key);
 PERFORM private.tennis_recovery_post_v1(p_player,10000,'emergency_loan_issued','loan:'||v_n,p_day,jsonb_build_object('loan_no',v_n,'principal',10000,'interest',2500,'total',12500));
 PERFORM private.tennis_recovery_pilot_notify_v1(p_player,CASE WHEN v_n=3 THEN 'loan_final' ELSE 'loan_issued' END,'loan:'||v_n,jsonb_build_object('loan_no',v_n,'amount',10000,'total',12500,'installment',2500,'remaining',3-v_n));
 RETURN v_balance+10000>=p_required;
END $f$;


CREATE OR REPLACE FUNCTION private.tennis_recovery_pilot_tick_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE p uuid; v_balance bigint; v_day integer; v_due integer; v_key text; v_tx jsonb; e record; l private.tennis_emergency_loans_v1%ROWTYPE; v_principal bigint; v_interest bigint; v_remaining bigint;
BEGIN
 IF (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN jsonb_build_object('status','global_mode_disabled_pilot'); END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 SELECT player_id INTO p FROM private.tennis_recovery_pilot_v1 WHERE enabled FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','not_enrolled'); END IF;
 IF EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND is_paused) OR (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 THEN RETURN jsonb_build_object('status','paused'); END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_day FROM public.get_current_game_day_internal_v1() d;
 PERFORM public.ensure_player_career_finance_v1(p);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p FOR UPDATE;
 SELECT * INTO l FROM private.tennis_emergency_loans_v1 WHERE player_id=p AND loan_no=1 FOR UPDATE;
 IF NOT FOUND THEN
   SELECT e1.contract_id,e1.game_absolute_day,e1.amount,s.first_name,s.last_name INTO e
   FROM public.staff_financial_events e1 JOIN public.player_staff_contracts c ON c.id=e1.contract_id AND c.player_id=e1.player_id JOIN public.staff_members s ON s.id=c.staff_id
   WHERE e1.player_id=p AND e1.event_type='weekly_salary' AND e1.status='pending' AND e1.game_absolute_day<=v_day
   ORDER BY e1.game_absolute_day,e1.contract_id LIMIT 1 FOR UPDATE OF e1;
   IF NOT FOUND OR v_balance>=e.amount THEN RETURN jsonb_build_object('status','no_eligible_shortfall'); END IF;
   IF e.amount-v_balance>10000 THEN RETURN jsonb_build_object('status','shortfall_exceeds_pilot_limit'); END IF;
   v_key:=format('staff-salary:%s:%s',e.contract_id,e.game_absolute_day);
   IF EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=p AND idempotency_key=v_key) THEN RAISE EXCEPTION 'Pilot salary already posted'; END IF;
   IF NOT private.tennis_recovery_pilot_issue_v1(p,e.amount,v_key,v_day) THEN RAISE EXCEPTION 'Pilot loan issue failed'; END IF;
   v_tx:=public.post_career_finance_transaction_v1(p,-e.amount,'staff','weekly_salary',format('%s %s — weekly salary',e.first_name,e.last_name),'staff_contract',e.contract_id::text,v_key,jsonb_build_object('contract_id',e.contract_id,'original_due_day',e.game_absolute_day),true,v_day);
   IF v_tx->>'status'<>'posted' THEN RAISE EXCEPTION 'Pilot salary posting failed'; END IF;
   UPDATE public.staff_financial_events SET status='posted',posted_at=now() WHERE player_id=p AND contract_id=e.contract_id AND game_absolute_day=e.game_absolute_day AND event_type='weekly_salary' AND status='pending';
   IF NOT FOUND THEN RAISE EXCEPTION 'Pilot salary status update failed'; END IF;
   RETURN jsonb_build_object('status','first_loan_issued','salary_paid',e.amount,'balance',v_tx->'balance','loan_debt',12500,'issued_day',v_day,'next_due_day',v_day+7);
 END IF;
 IF l.status<>'active' THEN RETURN jsonb_build_object('status','loan_completed'); END IF;
 v_due:=greatest(l.issued_day+(l.installments_paid+1)*7,coalesce(l.last_installment_day+7,l.issued_day+7));
 IF v_day<v_due THEN RETURN jsonb_build_object('status','not_due','next_due_day',v_due); END IF;
 v_key:='installment:'||l.loan_no||':'||(l.installments_paid+1);
 IF v_balance<2500 THEN
   PERFORM private.tennis_recovery_pilot_notify_v1(p,'missed_repayment','missed:'||v_key,jsonb_build_object('loan_no',l.loan_no,'amount',2500));
   RETURN jsonb_build_object('status','repayment_pending','next_due_day',v_due);
 END IF;
 v_principal:=least(2000,l.principal_remaining);v_interest:=least(500,l.interest_remaining);
 IF v_principal>0 THEN PERFORM private.tennis_recovery_post_v1(p,-v_principal,'emergency_loan_repayment',v_key||':principal',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
 IF v_interest>0 THEN PERFORM private.tennis_recovery_post_v1(p,-v_interest,'emergency_loan_interest',v_key||':interest',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
 v_remaining:=l.principal_remaining+l.interest_remaining-v_principal-v_interest;
 UPDATE private.tennis_emergency_loans_v1 SET principal_remaining=principal_remaining-v_principal,interest_remaining=interest_remaining-v_interest,installments_paid=installments_paid+1,last_installment_day=v_day,status=CASE WHEN v_remaining=0 THEN 'repaid' ELSE 'active' END WHERE player_id=p AND loan_no=1;
 UPDATE private.tennis_financial_recovery_state_v1 SET last_repayment_day=v_day,updated_at=now() WHERE player_id=p;
 PERFORM private.tennis_recovery_pilot_notify_v1(p,'repayment',v_key,jsonb_build_object('loan_no',1,'amount',v_principal+v_interest,'remaining_debt',v_remaining));
 IF v_remaining=0 THEN PERFORM private.tennis_recovery_pilot_notify_v1(p,'loan_repaid','repaid:1',jsonb_build_object('loan_no',1)); END IF;
 RETURN jsonb_build_object('status','installment_paid','remaining_debt',v_remaining,'amount',v_principal+v_interest,'next_due_day',CASE WHEN v_remaining>0 THEN v_day+7 ELSE NULL END);
END $f$;
CREATE OR REPLACE FUNCTION public.get_my_financial_recovery_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_player uuid; v_state private.tennis_financial_recovery_state_v1%ROWTYPE; v_loans jsonb; v_count integer; v_debt bigint; v_salary bigint; v_rent bigint; v_balance bigint;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 SELECT id INTO v_player FROM public.players WHERE owner_user_id=auth.uid() AND player_type='human' ORDER BY created_at DESC LIMIT 1;
 IF v_player IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=v_player;
 SELECT count(*),coalesce(sum(principal_remaining+interest_remaining),0),coalesce(jsonb_agg(jsonb_build_object('number',loan_no,'status',status,'remaining',principal_remaining+interest_remaining,'issued_day',issued_day,'installments_paid',installments_paid) ORDER BY loan_no),'[]') INTO v_count,v_debt,v_loans FROM private.tennis_emergency_loans_v1 WHERE player_id=v_player;
 SELECT coalesce(sum(amount),0) INTO v_salary FROM public.staff_financial_events WHERE player_id=v_player AND status='pending' AND event_type='weekly_salary';
 SELECT coalesce(sum(amount),0) INTO v_rent FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=v_player AND status='pending';
 SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=v_player;
 RETURN jsonb_build_object('enabled',EXISTS(SELECT 1 FROM private.tennis_recovery_pilot_v1 WHERE player_id=v_player AND enabled),'balance',coalesce(v_balance,0),'loans_used',v_count,'loans_remaining',3-v_count,'loan_debt',v_debt,'residual_debt',coalesce(v_state.residual_debt,0),'pending_salary',v_salary,'pending_rent',v_rent,'bankruptcy_day',v_state.bankruptcy_day,'renting',v_state.renting_since_day IS NOT NULL,'monthly_rent',coalesce(v_state.monthly_rent,0),'loans',v_loans);
END $f$;
REVOKE ALL ON FUNCTION public.get_my_financial_recovery_v1() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_my_financial_recovery_v1() TO authenticated,service_role;

REVOKE ALL ON FUNCTION private.tennis_recovery_notify_v1(uuid,text,text,jsonb),private.tennis_recovery_post_v1(uuid,bigint,text,text,integer,jsonb),private.tennis_recovery_pilot_notify_v1(uuid,text,text,jsonb),private.tennis_recovery_pilot_issue_v1(uuid,bigint,text,integer),private.tennis_recovery_pilot_tick_v1() FROM PUBLIC,anon,authenticated;
-- The singleton enrollment is a separate, explicitly authorized production operation.
SELECT cron.schedule('tennis-financial-recovery-pilot-v1','*/5 * * * *','select private.tennis_recovery_pilot_tick_v1();');
INSERT INTO public.system_monitor_processes(process_key,label,category,description,source_kind,source_ref,user_sensitive,incident_severity,expected_interval_minutes,stale_after_minutes,email_alerts_enabled,is_enabled)
VALUES('cron:tennis-financial-recovery-pilot-v1','Financial recovery pilot','Finance','First-loan-only repayment worker; no automatic liquidation.','cron','tennis-financial-recovery-pilot-v1',true,'high',5,20,true,true)
ON CONFLICT(process_key) DO NOTHING;
