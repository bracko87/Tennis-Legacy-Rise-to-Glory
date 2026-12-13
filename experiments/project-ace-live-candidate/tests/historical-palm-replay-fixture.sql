-- Local CI replay prerequisite ONLY; never install in a deployed database.
-- Historical week-3 test data assumes a human participant already exists.
-- Use a synthetic UUID, reserved invalid email and the literal display label
-- required by the original test-data migration. No real account data is copied.
DO $fixture$
BEGIN
 IF current_setting('ace.local_historical_replay',true) IS DISTINCT FROM 'fixture-ci-only'
 THEN RAISE EXCEPTION 'Historical fixture requires explicit local CI marker'; END IF;
 IF EXISTS(SELECT 1 FROM auth.users WHERE id='aece0000-0000-4000-8000-000000000001')
 OR EXISTS(SELECT 1 FROM public.players WHERE first_name='Aleksandar' AND last_name='Levnajic' AND owner_user_id IS NOT NULL)
 THEN RAISE EXCEPTION 'Expected an empty human-participant fixture'; END IF;
 INSERT INTO auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
 VALUES('aece0000-0000-4000-8000-000000000001','authenticated','authenticated','ace-historical-fixture@example.invalid',
 '{"provider":"email","providers":["email"]}'::jsonb,
 '{"username":"ace_replay_fixture","birthday_month":1,"birthday_day":1,"birthday_year":2000}'::jsonb,now(),now());
 INSERT INTO public.players(id,owner_user_id,world,first_name,last_name,country_code,player_type,moderation_status,home_city)
 VALUES('aece0000-0000-4000-8000-000000000002','aece0000-0000-4000-8000-000000000001','ATP','Aleksandar','Levnajic','DE','human','approved', (SELECT city FROM public.player_home_city_options WHERE country_code='DE' AND is_active ORDER BY sort_order,city LIMIT 1));
END
$fixture$;
