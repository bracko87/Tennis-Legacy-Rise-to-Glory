-- DRAFT: isolated database only. Do not run against production.
-- Transaction intentionally rolls back. Explicit season 2 editions are a test assumption.
DO $$ BEGIN IF current_database() <> 'tennis_expansion70_test' THEN RAISE EXCEPTION 'Wrong database'; END IF; END $$;
BEGIN;
CREATE TEMP TABLE expansion_candidates(city text,country_code text,category_code text,surface text,environment text,latitude float8,longitude float8,first_season int,calendar_month int,month_week int,season_week int) ON COMMIT DROP;
INSERT INTO expansion_candidates VALUES
('Trondheim','NO','futures_15','clay','outdoor',63.43,10.4,1,7,1,27),
('Oulu','FI','futures_15','hard','outdoor',65.01,25.47,1,7,2,28),
('Saskatoon','CA','challenger_50','hard','outdoor',52.13,-106.67,1,7,3,29),
('Innsbruck','AT','challenger_50','clay','outdoor',47.27,11.39,1,7,4,30),
('Galway','IE','futures_15','hard','outdoor',53.27,-9.05,1,7,1,27),
('Tartu','EE','futures_25','clay','outdoor',58.38,26.72,1,7,2,28),
('Gdańsk','PL','challenger_50','clay','outdoor',54.35,18.65,1,8,1,31),
('Maribor','SI','futures_25','clay','outdoor',46.55,15.65,1,8,2,32),
('Akureyri','IS','futures_15','hard','indoor',65.68,-18.09,1,8,3,33),
('Kelowna','CA','futures_15','hard','outdoor',49.89,-119.5,1,8,4,34),
('Burlington','US','futures_15','hard','outdoor',44.48,-73.21,1,8,5,35),
('Hakodate','JP','challenger_50','hard','outdoor',41.77,140.73,1,8,1,31),
('Novi Sad','RS','challenger_50','clay','outdoor',45.27,19.83,1,9,1,36),
('Mostar','BA','futures_25','clay','outdoor',43.34,17.81,1,9,2,37),
('Sibiu','RO','futures_25','clay','outdoor',45.79,24.15,1,9,3,38),
('Burgas','BG','futures_15','clay','outdoor',42.5,27.47,1,9,4,39),
('Bishoftu','ET','futures_15','clay','outdoor',8.75,38.98,1,9,1,36),
('Dalian','CN','challenger_50','hard','outdoor',38.91,121.61,1,9,2,37),
('Paphos','CY','futures_15','hard','outdoor',34.78,32.42,1,10,1,40),
('Kalamata','GR','futures_25','clay','outdoor',37.04,22.11,1,10,2,41),
('Tirana','AL','challenger_50','clay','outdoor',41.33,19.82,1,10,3,42),
('Samarkand','UZ','futures_25','hard','outdoor',39.65,66.96,1,10,4,43),
('Daecheon','KR','futures_15','hard','outdoor',36.35,126.59,1,10,1,40),
('Pécs','HU','futures_15','hard','indoor',46.07,18.23,1,10,2,41),
('Salalah','OM','futures_15','hard','outdoor',17.02,54.09,1,11,1,44),
('Luxor','EG','futures_25','hard','outdoor',25.69,32.64,1,11,2,45),
('Swakopmund','NA','futures_25','hard','outdoor',-22.68,14.53,1,11,3,46),
('Tandil','AR','challenger_50','clay','outdoor',-37.32,-59.13,1,11,4,47),
('Pelotas','BR','futures_15','clay','outdoor',-31.77,-52.34,1,11,5,48),
('Tromsø','NO','futures_15','hard','indoor',69.65,18.96,1,11,1,44),
('Whakatāne','NZ','futures_15','hard','outdoor',-37.96,176.99,1,12,1,49),
('Albany','AU','challenger_50','hard','outdoor',-35.02,117.88,1,12,2,50),
('Matola','MZ','futures_25','hard','indoor',-25.96,32.46,1,12,3,51),
('La Serena','CL','challenger_50','clay','outdoor',-29.9,-71.25,1,12,4,52),
('San Rafael','AR','futures_25','clay','outdoor',-34.62,-68.33,1,12,1,49),
('Punta del Diablo','UY','futures_15','clay','outdoor',-34.04,-53.54,2,1,1,1),
('Tandragee','GB','futures_15','hard','indoor',54.35,-6.42,2,1,2,2),
('Timaru','NZ','challenger_50','hard','outdoor',-44.4,171.25,2,1,3,3),
('Esperance','AU','futures_15','hard','outdoor',-33.86,121.89,2,1,4,4),
('Muscat','OM','challenger_50','hard','outdoor',23.59,58.41,2,1,1,1),
('San Fernando','TT','futures_25','hard','outdoor',10.28,-61.46,2,1,2,2),
('Oaxaca','MX','challenger_50','hard','outdoor',17.07,-96.73,2,2,1,5),
('Ponce','PR','futures_25','hard','outdoor',18.01,-66.61,2,2,2,6),
('Mindelo','CV','futures_15','hard','outdoor',16.89,-24.99,2,2,3,7),
('Saint-Pierre','RE','futures_15','hard','indoor',-21.34,55.48,2,2,4,8),
('Kandy','LK','futures_15','clay','outdoor',7.29,80.64,2,2,1,5),
('Hua Hin','TH','challenger_50','hard','outdoor',12.57,99.96,2,2,2,6),
('Larnaca','CY','futures_25','hard','outdoor',34.92,33.63,2,3,1,9),
('Almería','ES','challenger_50','clay','outdoor',36.84,-2.46,2,3,2,10),
('Tétouan','MA','futures_25','clay','outdoor',35.57,-5.37,2,3,3,11),
('Biskra','DZ','futures_15','clay','outdoor',34.85,5.73,2,3,4,12),
('Pokhara','NP','futures_15','hard','outdoor',28.21,83.99,2,3,5,13),
('Rajkot','IN','futures_15','hard','outdoor',22.3,70.8,2,3,1,9),
('Faro','PT','challenger_50','hard','outdoor',37.02,-7.93,2,4,1,14),
('Jerez','ES','futures_25','clay','outdoor',36.69,-6.14,2,4,2,15),
('Patras','GR','futures_25','clay','outdoor',38.25,21.73,2,4,3,16),
('Sfax','TN','futures_15','clay','outdoor',34.74,10.76,2,4,4,17),
('Okayama','JP','challenger_50','hard','outdoor',34.66,133.93,2,4,1,14),
('Tainan','TW','futures_15','hard','outdoor',22.99,120.21,2,4,2,15),
('Trebinje','BA','futures_15','clay','outdoor',42.71,18.34,2,5,1,18),
('Ohrid','MK','challenger_50','clay','outdoor',41.12,20.8,2,5,2,19),
('Niš','RS','futures_25','clay','outdoor',43.32,21.9,2,5,3,20),
('Olomouc','CZ','futures_25','clay','outdoor',49.59,17.25,2,5,4,21),
('Passau','DE','futures_15','clay','outdoor',48.57,13.46,2,5,1,18),
('Lethbridge','CA','futures_15','hard','outdoor',49.69,-112.84,2,5,2,19),
('Limerick','IE','futures_15','grass','outdoor',52.66,-8.63,2,6,1,22),
('Stavanger','NO','challenger_50','hard','outdoor',58.97,5.73,2,6,2,23),
('Luleå','SE','futures_25','clay','outdoor',65.58,22.15,2,6,3,24),
('Ventspils','LV','futures_25','clay','outdoor',57.39,21.56,2,6,4,25),
('Lübeck','DE','challenger_50','clay','outdoor',53.87,10.69,2,6,5,26);
DO $$ BEGIN
IF (SELECT count(*) FROM expansion_candidates) <> 70 OR (SELECT count(DISTINCT lower(city)) FROM expansion_candidates) <> 70 THEN RAISE EXCEPTION 'Invalid candidate count'; END IF;
IF EXISTS(SELECT 1 FROM expansion_candidates c JOIN public.tournament_series s ON lower(trim(s.city))=lower(trim(c.city))) THEN RAISE EXCEPTION 'Existing city'; END IF;
IF EXISTS(SELECT 1 FROM expansion_candidates c WHERE NOT EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE (s.calendar_month,s.month_week,s.season_week)=(c.calendar_month,c.month_week,c.season_week))) THEN RAISE EXCEPTION 'Invalid calendar slot'; END IF;
END $$;
CREATE TEMP TABLE expansion_map ON COMMIT DROP AS
SELECT c.*,gen_random_uuid() AS series_id,t.id AS template_id,
'expansion70-'||lower(country_code)||'-'||row_number() OVER(ORDER BY city,country_code) AS slug
FROM expansion_candidates c CROSS JOIN LATERAL (
 SELECT s.id FROM public.tournament_series s JOIN public.tournament_prize_pools p ON p.tournament_series_id=s.id
 WHERE s.category_code=c.category_code AND (SELECT count(*) FROM public.tournament_prize_payouts pp WHERE pp.tournament_series_id=s.id)=8
 ORDER BY abs(p.announced_pool_usd-CASE c.category_code WHEN 'futures_15' THEN 20000 WHEN 'futures_25' THEN 33000 ELSE 65000 END),s.id LIMIT 1
) t;
DO $$ BEGIN IF (SELECT count(*) FROM expansion_map)<>70 THEN RAISE EXCEPTION 'Missing templates'; END IF; END $$;
INSERT INTO public.tournament_series(id,slug,name,city,country_code,category_code,surface,environment,latitude,longitude,is_active)
SELECT series_id,slug,city||CASE WHEN category_code='challenger_50' THEN ' Challenger' ELSE ' Futures' END,city,country_code,category_code,surface,environment,latitude,longitude,false FROM expansion_map;
INSERT INTO public.tournament_prize_pools(tournament_series_id,announced_pool_usd,distributed_pool_usd)
SELECT m.series_id,p.announced_pool_usd,0 FROM expansion_map m JOIN public.tournament_prize_pools p ON p.tournament_series_id=m.template_id;
INSERT INTO public.tournament_prize_payouts(tournament_series_id,stage_code,stage_label,draw_type,finisher_count,payout_per_player_usd,sort_order)
SELECT m.series_id,p.stage_code,p.stage_label,p.draw_type,p.finisher_count,p.payout_per_player_usd,p.sort_order FROM expansion_map m JOIN public.tournament_prize_payouts p ON p.tournament_series_id=m.template_id;
CREATE TEMP TABLE expansion_editions ON COMMIT DROP AS SELECT m.*,g.season_number,gen_random_uuid() AS edition_id FROM expansion_map m CROSS JOIN LATERAL generate_series(m.first_season,2) g(season_number);
INSERT INTO public.tournament_editions(id,tournament_series_id,season_number,status) SELECT edition_id,series_id,season_number,'scheduled' FROM expansion_editions;
INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week,phase,slot_order) SELECT edition_id,calendar_month,month_week,season_week,'full',1 FROM expansion_editions;
INSERT INTO public.tournament_world_competitions(tournament_edition_id,world,status) SELECT edition_id,w.world,'scheduled' FROM expansion_editions CROSS JOIN (VALUES ('ATP'),('WTA')) w(world);
DO $$ BEGIN
IF (SELECT count(*) FROM public.tournament_series s JOIN expansion_map m ON m.series_id=s.id)<>70 OR
(SELECT count(*) FROM public.tournament_prize_payouts p JOIN expansion_map m ON m.series_id=p.tournament_series_id)<>560 OR
(SELECT count(*) FROM public.tournament_editions e JOIN expansion_editions m ON m.edition_id=e.id)<>105 OR
(SELECT count(*) FROM public.tournament_schedule_slots s JOIN expansion_editions m ON m.edition_id=s.tournament_edition_id)<>105 OR
(SELECT count(*) FROM public.tournament_world_competitions w JOIN expansion_editions m ON m.edition_id=w.tournament_edition_id)<>210 THEN RAISE EXCEPTION 'Expansion count mismatch'; END IF;
END $$;
SELECT season_number,category_code,count(*) FROM expansion_editions GROUP BY 1,2 ORDER BY 1,2;
-- Rehearse expansion-only recurrence, including a repeated invocation.
CREATE TEMP TABLE recurrence_expected ON COMMIT DROP AS
SELECT m.series_id,g.season_number,m.calendar_month,m.month_week,m.season_week
FROM expansion_map m CROSS JOIN generate_series(3,4) g(season_number);
DO $$ BEGIN
FOR attempt IN 1..2 LOOP
 INSERT INTO public.tournament_editions(tournament_series_id,season_number,status)
 SELECT x.series_id,x.season_number,'scheduled' FROM recurrence_expected x
 WHERE NOT EXISTS (SELECT 1 FROM public.tournament_editions e WHERE e.tournament_series_id=x.series_id AND e.season_number=x.season_number);
 INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week,phase,slot_order)
 SELECT e.id,x.calendar_month,x.month_week,x.season_week,'full',1 FROM recurrence_expected x JOIN public.tournament_editions e ON e.tournament_series_id=x.series_id AND e.season_number=x.season_number
 WHERE NOT EXISTS (SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id);
 INSERT INTO public.tournament_world_competitions(tournament_edition_id,world,status)
 SELECT e.id,w.world,'scheduled' FROM recurrence_expected x JOIN public.tournament_editions e ON e.tournament_series_id=x.series_id AND e.season_number=x.season_number CROSS JOIN (VALUES ('ATP'),('WTA')) w(world)
 WHERE NOT EXISTS (SELECT 1 FROM public.tournament_world_competitions c WHERE c.tournament_edition_id=e.id AND c.world=w.world);
 IF EXISTS (SELECT 1 FROM recurrence_expected x WHERE
 (SELECT count(*) FROM public.tournament_editions e WHERE e.tournament_series_id=x.series_id AND e.season_number=x.season_number)<>1 OR
 (SELECT count(*) FROM public.tournament_editions e JOIN public.tournament_schedule_slots s ON s.tournament_edition_id=e.id WHERE e.tournament_series_id=x.series_id AND e.season_number=x.season_number AND (s.calendar_month,s.month_week,s.season_week,s.phase,s.slot_order)=(x.calendar_month,x.month_week,x.season_week,'full',1))<>1 OR
 (SELECT count(*) FROM public.tournament_editions e JOIN public.tournament_world_competitions c ON c.tournament_edition_id=e.id WHERE e.tournament_series_id=x.series_id AND e.season_number=x.season_number AND c.world IN ('ATP','WTA'))<>2) THEN RAISE EXCEPTION 'Recurrence mismatch'; END IF;
END LOOP;
END $$;
SELECT e.season_number,count(*) AS editions FROM public.tournament_editions e JOIN expansion_map m ON m.series_id=e.tournament_series_id GROUP BY 1 ORDER BY 1;
-- Independent expected calendar for expansion series, including negative tests.
CREATE TEMP VIEW expected_expansion_calendar AS
SELECT m.series_id,g.season_number,m.calendar_month,m.month_week,m.season_week
FROM expansion_map m CROSS JOIN LATERAL generate_series(m.first_season,4) g(season_number);
CREATE TEMP VIEW actual_expansion_calendar AS
SELECT e.tournament_series_id AS series_id,e.season_number,s.calendar_month,s.month_week,s.season_week
FROM public.tournament_editions e JOIN expansion_map m ON m.series_id=e.tournament_series_id
JOIN public.tournament_schedule_slots s ON s.tournament_edition_id=e.id;
CREATE TEMP VIEW expansion_calendar_differences AS
(SELECT * FROM expected_expansion_calendar EXCEPT ALL SELECT * FROM actual_expansion_calendar)
UNION ALL
(SELECT * FROM actual_expansion_calendar EXCEPT ALL SELECT * FROM expected_expansion_calendar);
DO $$ DECLARE v_id uuid; BEGIN
IF EXISTS(SELECT 1 FROM expansion_calendar_differences) THEN RAISE EXCEPTION 'Positive calendar check failed'; END IF;
SELECT e.id INTO v_id FROM public.tournament_editions e JOIN expansion_map m ON m.series_id=e.tournament_series_id WHERE e.season_number=2 LIMIT 1;
BEGIN
 DELETE FROM public.tournament_schedule_slots WHERE tournament_edition_id=v_id;
 IF NOT EXISTS(SELECT 1 FROM expansion_calendar_differences) THEN RAISE EXCEPTION 'Missing slot not detected'; END IF;
 RAISE SQLSTATE 'P7001';
EXCEPTION WHEN SQLSTATE 'P7001' THEN NULL;
END;
IF EXISTS(SELECT 1 FROM expansion_calendar_differences) THEN RAISE EXCEPTION 'Restoration failed'; END IF;
RAISE NOTICE 'PASS: expected calendar and missing-slot rejection';
END $$;
ROLLBACK;
