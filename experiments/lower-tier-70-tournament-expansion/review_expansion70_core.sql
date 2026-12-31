\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'tennis_expansion70_test' THEN RAISE EXCEPTION 'Private test database required'; END IF; END $guard$;
-- Review only. Run inside a transaction on a private database; no automatic production deployment.
CREATE SCHEMA IF NOT EXISTS control_center_private;
CREATE TABLE control_center_private.tennis_expansion70_manifest_v1 (
 slug text PRIMARY KEY, city text NOT NULL UNIQUE, country_code text NOT NULL,
 category_code text NOT NULL CHECK(category_code IN ('futures_15','futures_25','challenger_50')),
 surface text NOT NULL CHECK(surface IN ('clay','hard','grass')),
 environment text NOT NULL CHECK(environment IN ('indoor','outdoor')),
 latitude double precision NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 first_season int NOT NULL CHECK(first_season IN (1,2)),
 calendar_month int NOT NULL, month_week int NOT NULL, season_week int NOT NULL,
 CHECK((first_season=1 AND calendar_month BETWEEN 7 AND 12 AND season_week BETWEEN 27 AND 51)
 OR (first_season=2 AND calendar_month BETWEEN 1 AND 6 AND season_week BETWEEN 4 AND 26))
);
REVOKE ALL ON control_center_private.tennis_expansion70_manifest_v1 FROM PUBLIC;
INSERT INTO control_center_private.tennis_expansion70_manifest_v1 VALUES
('expansion70-01','Trondheim','NO','futures_15','clay','outdoor',63.43,10.4,1,7,1,27),
('expansion70-02','Oulu','FI','futures_15','hard','outdoor',65.01,25.47,1,7,2,28),
('expansion70-03','Saskatoon','CA','challenger_50','hard','outdoor',52.13,-106.67,1,7,3,29),
('expansion70-04','Innsbruck','AT','challenger_50','clay','outdoor',47.27,11.39,1,7,4,30),
('expansion70-05','Galway','IE','futures_15','hard','outdoor',53.27,-9.05,1,7,1,27),
('expansion70-06','Tartu','EE','futures_25','clay','outdoor',58.38,26.72,1,7,2,28),
('expansion70-07','Gdańsk','PL','challenger_50','clay','outdoor',54.35,18.65,1,8,1,31),
('expansion70-08','Maribor','SI','futures_25','clay','outdoor',46.55,15.65,1,8,2,32),
('expansion70-09','Banská Bystrica','SK','futures_15','hard','indoor',48.74,19.15,1,8,3,33),
('expansion70-10','Kelowna','CA','futures_15','hard','outdoor',49.89,-119.5,1,8,4,34),
('expansion70-11','Burlington','US','futures_15','hard','outdoor',44.48,-73.21,1,8,5,35),
('expansion70-12','Hakodate','JP','challenger_50','hard','outdoor',41.77,140.73,1,8,1,31),
('expansion70-13','Novi Sad','RS','challenger_50','clay','outdoor',45.27,19.83,1,9,1,36),
('expansion70-14','Mostar','BA','futures_25','clay','outdoor',43.34,17.81,1,9,2,37),
('expansion70-15','Sibiu','RO','futures_25','clay','outdoor',45.79,24.15,1,9,3,38),
('expansion70-16','Burgas','BG','futures_15','clay','outdoor',42.5,27.47,1,9,4,39),
('expansion70-17','Bishoftu','ET','futures_15','clay','outdoor',8.75,38.98,1,11,3,46),
('expansion70-18','Dalian','CN','challenger_50','hard','outdoor',38.91,121.61,1,9,2,37),
('expansion70-19','Paphos','CY','futures_15','hard','outdoor',34.78,32.42,1,10,1,40),
('expansion70-20','Kalamata','GR','futures_25','clay','outdoor',37.04,22.11,1,10,2,41),
('expansion70-21','Tirana','AL','challenger_50','clay','outdoor',41.33,19.82,1,10,3,42),
('expansion70-22','Samarkand','UZ','futures_25','hard','outdoor',39.65,66.96,1,10,4,43),
('expansion70-23','Daecheon','KR','futures_15','hard','outdoor',36.35,126.59,1,10,1,40),
('expansion70-24','Pécs','HU','futures_15','hard','indoor',46.07,18.23,1,10,2,41),
('expansion70-25','Salalah','OM','futures_15','hard','outdoor',17.02,54.09,1,11,1,44),
('expansion70-26','Luxor','EG','futures_25','hard','outdoor',25.69,32.64,1,11,2,45),
('expansion70-27','Swakopmund','NA','futures_25','hard','outdoor',-22.68,14.53,1,11,3,46),
('expansion70-28','Tandil','AR','challenger_50','clay','outdoor',-37.32,-59.13,1,11,4,47),
('expansion70-29','Pelotas','BR','futures_15','clay','outdoor',-31.77,-52.34,1,11,5,48),
('expansion70-30','Tromsø','NO','futures_15','hard','indoor',69.65,18.96,1,11,1,44),
('expansion70-31','Whakatāne','NZ','futures_15','hard','outdoor',-37.96,176.99,1,12,1,49),
('expansion70-32','Albany','AU','challenger_50','hard','outdoor',-35.02,117.88,1,12,2,50),
('expansion70-33','Matola','MZ','futures_25','hard','outdoor',-25.96,32.46,1,7,3,29),
('expansion70-34','La Serena','CL','challenger_50','clay','outdoor',-29.9,-71.25,1,12,2,50),
('expansion70-35','San Rafael','AR','futures_25','clay','outdoor',-34.62,-68.33,1,12,1,49),
('expansion70-36','Rocha','UY','futures_15','clay','outdoor',-34.48,-54.33,2,1,4,4),
('expansion70-37','Lisburn','GB','futures_15','hard','indoor',54.51,-6.04,2,2,3,7),
('expansion70-38','Timaru','NZ','challenger_50','hard','outdoor',-44.4,171.25,2,1,4,4),
('expansion70-39','Esperance','AU','futures_15','hard','outdoor',-33.86,121.89,2,1,4,4),
('expansion70-40','Muscat','OM','challenger_50','hard','outdoor',23.59,58.41,2,2,1,5),
('expansion70-41','San Fernando','TT','futures_25','hard','outdoor',10.28,-61.46,2,2,2,6),
('expansion70-42','Oaxaca','MX','challenger_50','hard','outdoor',17.07,-96.73,2,2,1,5),
('expansion70-43','Ponce','PR','futures_25','hard','outdoor',18.01,-66.61,2,2,2,6),
('expansion70-44','Mindelo','CV','futures_15','hard','outdoor',16.89,-24.99,2,2,3,7),
('expansion70-45','Saint-Pierre','RE','futures_15','hard','outdoor',-21.34,55.48,2,6,2,23),
('expansion70-46','Kandy','LK','futures_15','clay','outdoor',7.29,80.64,2,2,1,5),
('expansion70-47','Hua Hin','TH','challenger_50','hard','outdoor',12.57,99.96,2,2,2,6),
('expansion70-48','Larnaca','CY','futures_25','hard','outdoor',34.92,33.63,2,3,1,9),
('expansion70-49','Almería','ES','challenger_50','clay','outdoor',36.84,-2.46,2,3,2,10),
('expansion70-50','Tétouan','MA','futures_25','clay','outdoor',35.57,-5.37,2,3,3,11),
('expansion70-51','Biskra','DZ','futures_15','clay','outdoor',34.85,5.73,2,3,4,12),
('expansion70-52','Pokhara','NP','futures_15','hard','outdoor',28.21,83.99,2,3,5,13),
('expansion70-53','Rajkot','IN','futures_15','hard','outdoor',22.3,70.8,2,2,4,8),
('expansion70-54','Faro','PT','challenger_50','hard','outdoor',37.02,-7.93,2,4,1,14),
('expansion70-55','Jerez','ES','futures_25','clay','outdoor',36.69,-6.14,2,4,2,15),
('expansion70-56','Patras','GR','futures_25','clay','outdoor',38.25,21.73,2,4,3,16),
('expansion70-57','Sfax','TN','futures_15','clay','outdoor',34.74,10.76,2,4,4,17),
('expansion70-58','Okayama','JP','challenger_50','hard','outdoor',34.66,133.93,2,4,1,14),
('expansion70-59','Tainan','TW','futures_15','hard','outdoor',22.99,120.21,2,4,2,15),
('expansion70-60','Trebinje','BA','futures_15','clay','outdoor',42.71,18.34,2,5,1,18),
('expansion70-61','Ohrid','MK','challenger_50','clay','outdoor',41.12,20.8,2,5,2,19),
('expansion70-62','Niš','RS','futures_25','clay','outdoor',43.32,21.9,2,5,3,20),
('expansion70-63','Olomouc','CZ','futures_25','clay','outdoor',49.59,17.25,2,5,4,21),
('expansion70-64','Passau','DE','futures_15','clay','outdoor',48.57,13.46,2,5,1,18),
('expansion70-65','Lethbridge','CA','futures_15','hard','outdoor',49.69,-112.84,2,5,2,19),
('expansion70-66','Limerick','IE','futures_15','hard','outdoor',52.66,-8.63,2,6,1,22),
('expansion70-67','Stavanger','NO','challenger_50','hard','outdoor',58.97,5.73,2,6,2,23),
('expansion70-68','Luleå','SE','futures_25','clay','outdoor',65.58,22.15,2,6,3,24),
('expansion70-69','Ventspils','LV','futures_25','clay','outdoor',57.39,21.56,2,6,4,25),
('expansion70-70','Lübeck','DE','challenger_50','clay','outdoor',53.87,10.69,2,6,5,26);

-- Compare to the approved manifest, never to the target calendar itself.
CREATE FUNCTION control_center_private.tennis_expansion70_calendar_ok_v1(p_season integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO pg_catalog, public, control_center_private AS $f$
WITH wanted AS (
 SELECT m.*,s.id AS series_id FROM control_center_private.tennis_expansion70_manifest_v1 m
 LEFT JOIN public.tournament_series s ON s.slug=m.slug
 WHERE m.first_season<=p_season
), actual AS (
 SELECT e.id,e.tournament_series_id,s.slug FROM public.tournament_editions e
 JOIN public.tournament_series s ON s.id=e.tournament_series_id
 WHERE e.season_number=p_season AND s.slug LIKE 'expansion70-%'
), expected_slots AS (
 SELECT slug,calendar_month,month_week,season_week,'full'::text phase,1 slot_order FROM wanted
), actual_slots AS (
 SELECT a.slug,sl.calendar_month::int,sl.month_week::int,sl.season_week::int,sl.phase,sl.slot_order::int
 FROM actual a JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=a.id
), expected_worlds AS (
 SELECT slug,w.world FROM wanted CROSS JOIN (VALUES('ATP'),('WTA')) w(world)
), actual_worlds AS (
 SELECT a.slug,c.world FROM actual a JOIN public.tournament_world_competitions c ON c.tournament_edition_id=a.id
)
SELECT p_season>=1
 AND (SELECT count(*) FROM wanted)=CASE WHEN p_season=1 THEN 35 ELSE 70 END
 AND NOT EXISTS (
   SELECT 1 FROM wanted m LEFT JOIN public.tournament_series s ON s.id=m.series_id
   WHERE s.id IS NULL OR (s.city,s.country_code,s.category_code,s.surface,s.environment,s.latitude,s.longitude)
      IS DISTINCT FROM (m.city,m.country_code,m.category_code,m.surface,m.environment,m.latitude,m.longitude)
 )
 AND NOT EXISTS ((SELECT slug FROM wanted EXCEPT ALL SELECT slug FROM actual)
    UNION ALL (SELECT slug FROM actual EXCEPT ALL SELECT slug FROM wanted))
 AND NOT EXISTS ((SELECT * FROM expected_slots EXCEPT ALL SELECT * FROM actual_slots)
    UNION ALL (SELECT * FROM actual_slots EXCEPT ALL SELECT * FROM expected_slots))
 AND NOT EXISTS ((SELECT * FROM expected_worlds EXCEPT ALL SELECT * FROM actual_worlds)
    UNION ALL (SELECT * FROM actual_worlds EXCEPT ALL SELECT * FROM expected_worlds))
$f$;
REVOKE ALL ON FUNCTION control_center_private.tennis_expansion70_calendar_ok_v1(integer) FROM PUBLIC;

-- Use the same transaction/advisory lock for initial creation and each annual preparation.
-- Never repair/overwrite an already existing edition: drift or partial rows fail closed.
CREATE FUNCTION control_center_private.prepare_tennis_expansion70_calendar_v1(p_season integer)
RETURNS integer LANGUAGE plpgsql SET search_path TO pg_catalog, public, control_center_private AS $f$
DECLARE v_added integer;
BEGIN
 IF p_season IS NULL OR p_season<1 THEN RAISE EXCEPTION 'Invalid expansion season'; END IF;
 PERFORM pg_advisory_xact_lock(2026,70001);
 IF (SELECT count(*) FROM control_center_private.tennis_expansion70_manifest_v1)<>70 THEN
    RAISE EXCEPTION 'Invalid expansion manifest'; END IF;
 WITH new_editions AS (
   INSERT INTO public.tournament_editions(tournament_series_id,season_number,status)
   SELECT s.id,p_season,'scheduled' FROM control_center_private.tennis_expansion70_manifest_v1 m
   JOIN public.tournament_series s ON s.slug=m.slug WHERE m.first_season<=p_season
   ON CONFLICT (tournament_series_id,season_number) DO NOTHING
   RETURNING id,tournament_series_id
 ), slots AS (
   INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week,phase,slot_order)
   SELECT e.id,m.calendar_month,m.month_week,m.season_week,'full',1
   FROM new_editions e JOIN public.tournament_series s ON s.id=e.tournament_series_id
   JOIN control_center_private.tennis_expansion70_manifest_v1 m ON m.slug=s.slug RETURNING id
 ), comps AS (
   INSERT INTO public.tournament_world_competitions(tournament_edition_id,world,status)
   SELECT e.id,w.world,'scheduled' FROM new_editions e CROSS JOIN (VALUES('ATP'),('WTA')) w(world) RETURNING id
 )
 SELECT count(*) INTO v_added FROM new_editions;
 IF NOT control_center_private.tennis_expansion70_calendar_ok_v1(p_season) THEN
   RAISE EXCEPTION 'Expansion calendar mismatch for season %',p_season;
 END IF;
 RETURN v_added;
END
$f$;
REVOKE ALL ON FUNCTION control_center_private.prepare_tennis_expansion70_calendar_v1(integer) FROM PUBLIC;

-- Initial insert only. Approved bundled artwork is keyed by stable expansion slug.
-- Reject existing city names, including accent/space variations, and never overwrite any series.
DO $f$
BEGIN
 PERFORM pg_advisory_xact_lock(2026,70001);
 IF EXISTS (SELECT 1 FROM control_center_private.tennis_expansion70_manifest_v1 m
 JOIN public.tournament_series s ON s.slug=m.slug OR
 lower(regexp_replace(translate(s.city,'áàâäãåčćçéèêëíìîïłñńóòôöõřśšúùûüýžźżÁÀÂÄÃÅČĆÇÉÈÊËÍÌÎÏŁÑŃÓÒÔÖÕŘŚŠÚÙÛÜÝŽŹŻ','aaaaaaccceeeeiiiilnnooooorssuuuuyzzzAAAAAACCCEEEEIIIILNNOOOOORSSUUUUYZZZ'),'[^[:alnum:]]','','g'))
 =lower(regexp_replace(translate(m.city,'áàâäãåčćçéèêëíìîïłñńóòôöõřśšúùûüýžźżÁÀÂÄÃÅČĆÇÉÈÊËÍÌÎÏŁÑŃÓÒÔÖÕŘŚŠÚÙÛÜÝŽŹŻ','aaaaaaccceeeeiiiilnnooooorssuuuuyzzzAAAAAACCCEEEEIIIILNNOOOOORSSUUUUYZZZ'),'[^[:alnum:]]','','g')))
 THEN RAISE EXCEPTION 'Existing city or expansion slug'; END IF;
 IF EXISTS(SELECT 1 FROM control_center_private.tennis_expansion70_manifest_v1 m WHERE NOT EXISTS(
 SELECT 1 FROM public.tournament_schedule_slots s WHERE (s.calendar_month,s.month_week,s.season_week)=(m.calendar_month,m.month_week,m.season_week)))
 THEN RAISE EXCEPTION 'Calendar slot is not in the existing game schedule'; END IF;
END
$f$;
CREATE TEMP TABLE expansion70_install_map ON COMMIT DROP AS
SELECT m.*,gen_random_uuid() AS series_id,t.id AS template_id
FROM control_center_private.tennis_expansion70_manifest_v1 m CROSS JOIN LATERAL (
 SELECT s.id FROM public.tournament_series s JOIN public.tournament_prize_pools p ON p.tournament_series_id=s.id
 WHERE s.category_code=m.category_code AND
 (SELECT count(*) FROM public.tournament_prize_payouts pp WHERE pp.tournament_series_id=s.id)=8
 ORDER BY abs(p.announced_pool_usd-CASE m.category_code WHEN 'futures_15' THEN 20000 WHEN 'futures_25' THEN 33000 ELSE 65000 END),s.id LIMIT 1
) t;
DO $f$ BEGIN IF (SELECT count(*) FROM expansion70_install_map)<>70 THEN RAISE EXCEPTION 'Missing prize templates'; END IF; END $f$;
INSERT INTO public.tournament_series(id,slug,name,city,country_code,category_code,surface,environment,latitude,longitude,is_active,logo_url)
SELECT series_id,slug,city||CASE WHEN category_code='challenger_50' THEN ' Challenger' ELSE ' Futures' END,city,country_code,category_code,surface,environment,latitude,longitude,false,'/tournament-logos/expansion70/'||slug||'.webp' FROM expansion70_install_map;
INSERT INTO public.tournament_prize_pools(tournament_series_id,announced_pool_usd,distributed_pool_usd)
SELECT m.series_id,p.announced_pool_usd,0 FROM expansion70_install_map m JOIN public.tournament_prize_pools p ON p.tournament_series_id=m.template_id;
INSERT INTO public.tournament_prize_payouts(tournament_series_id,stage_code,stage_label,draw_type,finisher_count,payout_per_player_usd,sort_order)
SELECT m.series_id,p.stage_code,p.stage_label,p.draw_type,p.finisher_count,p.payout_per_player_usd,p.sort_order FROM expansion70_install_map m JOIN public.tournament_prize_payouts p ON p.tournament_series_id=m.template_id;
SELECT control_center_private.prepare_tennis_expansion70_calendar_v1(1) AS season1_added;
SELECT control_center_private.prepare_tennis_expansion70_calendar_v1(2) AS season2_added;
-- Keep inactive for private review. Activation requires a separate approved release.
