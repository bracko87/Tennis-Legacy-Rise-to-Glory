-- Run after fixture and candidate migration.
DO $$ BEGIN
 IF (SELECT preferred_start FROM ace_doubles_review_private.weekly_doubles_window_v2(23,29))<>23 THEN RAISE EXCEPTION 'One-week start';END IF;
 IF (SELECT preferred_start FROM ace_doubles_review_private.weekly_doubles_window_v2(30,43))<>37 THEN RAISE EXCEPTION 'Two-week main start';END IF;
 IF (SELECT earliest_start FROM ace_doubles_review_private.weekly_doubles_window_v2(30,43))<>35 THEN RAISE EXCEPTION 'Weekend bound';END IF;
 IF EXISTS(SELECT 1 FROM unnest(array[4,8,16,32,64]) b WHERE ace_doubles_review_private.doubles_round_offset_v2(b,1)<>0 OR ace_doubles_review_private.doubles_round_offset_v2(b,ceil(log(2::numeric,b::numeric))::integer)<>5) THEN RAISE EXCEPTION 'Round offsets';END IF;
END $$;
insert into tournament_series values(fixture_uuid('s'),'challenger_125','hard','Quimper','FR',0,0),(fixture_uuid('g'),'grand_slam_2000','hard','Paris','FR',0,0);
insert into tournament_editions values(fixture_uuid('e'),fixture_uuid('s'),1,'scheduled',23,29),(fixture_uuid('ge'),fixture_uuid('g'),1,'scheduled',30,43);
insert into tournament_world_competitions values(fixture_uuid('c'),fixture_uuid('e'),'ATP','scheduled'),(fixture_uuid('gc'),fixture_uuid('ge'),'WTA','scheduled');
insert into tournament_categories values('challenger_125',2,false,false),('grand_slam_2000',2,true,false);
insert into tournament_schedule_slots values(fixture_uuid('e'),4,'full',1),(fixture_uuid('ge'),5,'qualification',1),(fixture_uuid('ge'),6,'main_draw',2);
insert into tournament_doubles_settings values(fixture_uuid('s'),true,16,105,180),(fixture_uuid('g'),true,64,105,180);
insert into tournament_match_scheduling_rules values('challenger_125',1,array[600,750,900,1050,1200]::smallint[],array[1290]::smallint[]),('grand_slam_2000',1,array[600,750,900,1050,1200]::smallint[],array[1290]::smallint[]);
insert into tournament_doubles_teams(id,competition_id,player1_id,player2_id,status) values
(fixture_uuid('t1'),fixture_uuid('c'),fixture_uuid('p1'),fixture_uuid('p2'),'active'),
(fixture_uuid('t2'),fixture_uuid('c'),fixture_uuid('p3'),fixture_uuid('p4'),'active'),
(fixture_uuid('g1'),fixture_uuid('gc'),fixture_uuid('p5'),fixture_uuid('p6'),'active'),
(fixture_uuid('g2'),fixture_uuid('gc'),fixture_uuid('p7'),fixture_uuid('p8'),'active');
insert into tournament_doubles_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,team1_id,team2_id,status)
values(fixture_uuid('r1'),fixture_uuid('c'),1,'Round of 16',1,16,4,1,fixture_uuid('t1'),fixture_uuid('t2'),'scheduled'),
(fixture_uuid('gr1'),fixture_uuid('gc'),1,'Round of 64',1,64,6,1,fixture_uuid('g1'),fixture_uuid('g2'),'scheduled');
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('r1')); IF j->>'status'<>'scheduled' OR (j->>'day')::int<>1 THEN RAISE EXCEPTION 'Early one-week start %',j;END IF;
 j:=public.schedule_doubles_match_v1(fixture_uuid('gr1')); IF j->>'status'<>'scheduled' OR (j->>'season_week')::int<>6 OR (j->>'day')::int<>1 THEN RAISE EXCEPTION 'Grand Slam week two %',j;END IF;
 IF ace_doubles_review_private.qualifier_places_v1(fixture_uuid('gc'))<>0 THEN RAISE EXCEPTION 'Future qualification not disabled';END IF;
END $$;
-- Courts booked on week-two Monday may fall back to the last qualification-week day.
insert into tournament_matches(id,competition_id,draw_type,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,actual_duration_minutes,status)
values(fixture_uuid('courtblock'),fixture_uuid('gc'),'main_draw',6,1,0,1,1439,'scheduled');
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('gr1')); IF (j->>'season_week')::int<>5 OR (j->>'day')::int<>7 THEN RAISE EXCEPTION 'Weekend fallback %',j;END IF;
END $$;
delete from tournament_matches where id=fixture_uuid('courtblock');
-- Daily cap and recovery are preserved with the real production conflict helpers.
insert into tournament_matches(id,competition_id,draw_type,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,actual_duration_minutes,status,player1_id)
values(fixture_uuid('s1'),fixture_uuid('c'),'main_draw',4,1,600,1,150,'scheduled',fixture_uuid('p1'));
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('r1')); IF (j->>'day')::int<>1 OR (j->>'start_minute')::int<930 THEN RAISE EXCEPTION 'Recovery violated %',j;END IF;
END $$;
insert into tournament_matches(id,competition_id,draw_type,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,actual_duration_minutes,status,player1_id)
values(fixture_uuid('s2'),fixture_uuid('c'),'main_draw',4,1,1100,1,100,'scheduled',fixture_uuid('p1'));
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('r1')); IF (j->>'day')::int<>2 THEN RAISE EXCEPTION 'Daily cap violated %',j;END IF;
END $$;
delete from tournament_matches where id in (fixture_uuid('s1'),fixture_uuid('s2'));
-- Keep an existing legacy qualification draw intact.
insert into tournament_doubles_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,status)
values(fixture_uuid('qual'),fixture_uuid('gc'),101,'Qualification',1,64,5,1,'completed');
DO $$ BEGIN IF ace_doubles_review_private.qualifier_places_v1(fixture_uuid('gc'))<>8 THEN RAISE EXCEPTION 'Legacy qualification changed';END IF; END $$;
-- Final cannot run on the day of a completed semifinal: recover on next day.
update fixture_clock set value=29*86400+18*3600;
insert into tournament_doubles_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,team1_id,team2_id,status)
values(fixture_uuid('semi'),fixture_uuid('c'),3,'Semifinal',1,16,4,7,600,fixture_uuid('t1'),fixture_uuid('t2'),'completed'),
(fixture_uuid('final'),fixture_uuid('c'),4,'Final',1,16,4,7,null,fixture_uuid('t1'),fixture_uuid('t2'),'scheduled');
insert into ace_doubles_review_private.archives values(fixture_uuid('semi'),true,29*86400+12*3600);
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('final'));
 IF j->>'status'<>'scheduled' OR (j->>'season_week')::int<>5 OR (j->>'day')::int<>1 THEN RAISE EXCEPTION 'Next day extension %',j;END IF;
 IF NOT EXISTS(select 1 from public.player_commitment_locations_v1(fixture_uuid('p1')) l where l.reference_id=fixture_uuid('c')::text and l.end_absolute_day=30) THEN RAISE EXCEPTION 'Travel end not extended';END IF;
END $$;
-- A new travel conflict must stop the match, rather than silently disregard it.
insert into player_calendar_commitments values(fixture_uuid('p1'),null,'committed',fixture_uuid('other'),'training_camp',30,32);
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('final')); IF j->>'status'<>'no_valid_slot' THEN RAISE EXCEPTION 'Travel conflict ignored %',j;END IF;
END $$;
delete from player_calendar_commitments;
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('final')); IF j->>'status'<>'scheduled' THEN RAISE EXCEPTION 'Recovery failed %',j;END IF;
END $$;
update fixture_clock set value=30*86400+600*60;
-- Old fixture R1 should not route on a stale day; mark it complete.
update tournament_doubles_matches set status='completed' where id=fixture_uuid('r1');
DO $$ DECLARE j jsonb; BEGIN
 j:=public.process_due_doubles_matches_v1(); IF NOT EXISTS(select 1 from tournament_doubles_matches where id=fixture_uuid('final') and status='in_progress') THEN RAISE EXCEPTION 'Extended match rejected at start %',j;END IF;
END $$;
select 'weekly scheduling fixture passed' result;

-- Final priority: after an extended final a next-day qualifier and feeder can be moved.
UPDATE fixture_clock SET value=29*86400+18*3600;
UPDATE tournament_doubles_matches SET status='scheduled' WHERE id=fixture_uuid('final');
INSERT INTO tournament_series VALUES(fixture_uuid('ros'),'challenger_125','hard','Rosario','AR',0,0);
INSERT INTO tournament_editions VALUES(fixture_uuid('re'),fixture_uuid('ros'),1,'scheduled',30,36);
INSERT INTO tournament_world_competitions VALUES(fixture_uuid('rc'),fixture_uuid('re'),'ATP','scheduled');
INSERT INTO tournament_schedule_slots VALUES(fixture_uuid('re'),5,'full',1);
INSERT INTO tournament_entries VALUES(fixture_uuid('p1'),fixture_uuid('rc'),'active','qualification');
INSERT INTO tournament_matches(id,competition_id,draw_type,round_number,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,estimated_duration_minutes,status,player1_id,player2_id)
VALUES(fixture_uuid('qr1'),fixture_uuid('rc'),'qualification',1,1,16,5,1,600,1,150,'scheduled',fixture_uuid('p1'),fixture_uuid('qop')),
(fixture_uuid('qr2'),fixture_uuid('rc'),'qualification',2,1,16,5,2,600,1,150,'scheduled',null,null);
INSERT INTO players VALUES(fixture_uuid('qop'),fixture_uuid('owner'));
DO $$ DECLARE j jsonb; BEGIN
 j:=public.schedule_doubles_match_v1(fixture_uuid('final'));
 IF j->>'status'<>'scheduled' THEN RAISE EXCEPTION 'Final priority refused %',j; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_matches WHERE id=fixture_uuid('qr1') AND scheduled_day=2 AND status='scheduled') THEN RAISE EXCEPTION 'Qualifier did not move'; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_matches WHERE id=fixture_uuid('qr2') AND scheduled_day=2 AND scheduled_start_minute>=930) THEN RAISE EXCEPTION 'Feeder did not move safely'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fixture_notices WHERE key='final-priority-move:'||fixture_uuid('qr1')::text||':'||fixture_uuid('qop')::text) THEN RAISE EXCEPTION 'Missing opponent notification'; END IF;
 IF NOT ace_doubles_review_private.final_priority_v1(fixture_uuid('final'),30*1440+600,30*1440+705) THEN RAISE EXCEPTION 'Retry failed'; END IF;
END $$;
-- Impossible long-haul next entry: use normal travel no-show outcome, no fabricated simulation.
DELETE FROM tournament_matches WHERE id IN (fixture_uuid('qr1'),fixture_uuid('qr2'));
UPDATE tournament_series SET city='Impossible' WHERE id=fixture_uuid('ros');
INSERT INTO tournament_matches(id,competition_id,draw_type,round_number,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,estimated_duration_minutes,status,player1_id,player2_id)
VALUES(fixture_uuid('impossible'),fixture_uuid('rc'),'main_draw',1,1,32,5,1,600,1,150,'scheduled',fixture_uuid('p1'),fixture_uuid('qop'));
DO $$ BEGIN
 IF NOT ace_doubles_review_private.final_priority_v1(fixture_uuid('final'),30*1440+600,30*1440+705) THEN RAISE EXCEPTION 'Impossible entry unresolved'; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_matches WHERE id=fixture_uuid('impossible') AND status='completed' AND winner_id=fixture_uuid('qop') AND completion_reason='travel_no_show') THEN RAISE EXCEPTION 'Incorrect walkover'; END IF;
 IF EXISTS(SELECT 1 FROM tournament_match_simulations WHERE match_id=fixture_uuid('impossible')) THEN RAISE EXCEPTION 'Fabricated simulation'; END IF;
END $$;
SELECT 'final priority smoke passed' result;

-- Doubles withdrawal includes the partner and keeps the normal team walkover outcome.
INSERT INTO tournament_doubles_teams(id,competition_id,player1_id,player2_id,status) VALUES
 (fixture_uuid('next_team'),fixture_uuid('rc'),fixture_uuid('p2'),fixture_uuid('next_partner'),'active'),
 (fixture_uuid('next_opp'),fixture_uuid('rc'),fixture_uuid('op1'),fixture_uuid('op2'),'active');
INSERT INTO players VALUES(fixture_uuid('p2'),fixture_uuid('ownerp2')),(fixture_uuid('next_partner'),fixture_uuid('ownerpartner'));
INSERT INTO tournament_doubles_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,estimated_duration_minutes,team1_id,team2_id,status)
VALUES(fixture_uuid('next_doubles'),fixture_uuid('rc'),1,'Round of 16',1,16,5,1,750,1,105,fixture_uuid('next_team'),fixture_uuid('next_opp'),'scheduled');
DO $$ BEGIN
 IF NOT ace_doubles_review_private.priority_pending_final_v1(fixture_uuid('next_doubles')) THEN RAISE EXCEPTION 'Pending-final start guard failed'; END IF;
 IF NOT ace_doubles_review_private.final_priority_v1(fixture_uuid('final'),30*1440+600,30*1440+705) THEN RAISE EXCEPTION 'Doubles priority withdrawal failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_doubles_matches WHERE id=fixture_uuid('next_doubles') AND status='walkover' AND winner_team_id=fixture_uuid('next_opp') AND completion_reason='team_withdrawal') THEN RAISE EXCEPTION 'Doubles walkover missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_doubles_teams WHERE id=fixture_uuid('next_team') AND status='withdrawn') THEN RAISE EXCEPTION 'Team withdrawal missing'; END IF;
 IF (SELECT count(*) FROM fixture_notices WHERE key LIKE 'final-priority-withdraw:'||fixture_uuid('next_doubles')::text||':%')<>2 THEN RAISE EXCEPTION 'Both partners not notified'; END IF;
 IF NOT ace_doubles_review_private.final_priority_v1(fixture_uuid('final'),30*1440+600,30*1440+705) THEN RAISE EXCEPTION 'Withdrawal retry not idempotent'; END IF;
END $$;
-- Actual overrun: originally safe travel becomes late, normal settlement hook moves the next match.
UPDATE tournament_series SET city='Rosario' WHERE id=fixture_uuid('ros');
INSERT INTO tournament_entries VALUES(fixture_uuid('p3'),fixture_uuid('rc'),'active','main_draw');
INSERT INTO tournament_matches(id,competition_id,draw_type,round_number,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,estimated_duration_minutes,status,player1_id,player2_id)
VALUES(fixture_uuid('overrun'),fixture_uuid('rc'),'main_draw',1,2,32,5,2,600,1,150,'scheduled',fixture_uuid('p3'),fixture_uuid('overrun_opp'));
DO $$ BEGIN
 IF NOT ace_doubles_review_private.final_priority_v1(fixture_uuid('final'),30*1440+600,30*1440+705) THEN RAISE EXCEPTION 'Safe travel refused'; END IF;
 IF NOT EXISTS(SELECT 1 FROM tournament_matches WHERE id=fixture_uuid('overrun') AND scheduled_start_minute=600 AND scheduled_day=2) THEN RAISE EXCEPTION 'Safe match unnecessarily moved';END IF;
END $$;
UPDATE tournament_doubles_matches SET status='completed' WHERE id=fixture_uuid('final');
INSERT INTO ace_doubles_review_private.archives VALUES(fixture_uuid('final'),true,30*86400+18*3600);
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM tournament_matches WHERE id=fixture_uuid('overrun') AND scheduled_day=2 AND scheduled_start_minute>=804) THEN RAISE EXCEPTION 'Actual overrun not accommodated'; END IF;
 IF ace_doubles_review_private.priority_pending_final_v1(fixture_uuid('overrun')) THEN RAISE EXCEPTION 'Settled final still blocks'; END IF;
END $$;
SELECT 'partner withdrawal and actual overrun passed' result;
