BEGIN;
DO $guard$
BEGIN
 IF current_database()<>'ace_review' OR NOT EXISTS(SELECT 1 FROM ace_migration_fixture.guard WHERE singleton AND marker='ace-disposable-ci-v025') THEN RAISE EXCEPTION 'Disposable review database required'; END IF;
END $guard$;
CREATE SCHEMA ace_integrated_replay_fixture;
-- Explicit creation schema; pg_catalog must never be the creation target.
SET LOCAL search_path=ace_integrated_replay_fixture,pg_catalog,pg_temp;
CREATE TABLE checkpoint(id text PRIMARY KEY,revision bigint NOT NULL CHECK(revision>=0),payload jsonb NOT NULL);
CREATE TABLE request_receipt(id text REFERENCES checkpoint(id),request_id text,request jsonb NOT NULL,revision bigint NOT NULL,PRIMARY KEY(id,request_id));
CREATE TABLE match_receipt(id text REFERENCES checkpoint(id),match_id text,payload jsonb NOT NULL,PRIMARY KEY(id,match_id));
CREATE TABLE result_receipt(id text REFERENCES checkpoint(id),player_id text,payload jsonb NOT NULL,PRIMARY KEY(id,player_id));
CREATE TABLE prize_receipt(id text REFERENCES checkpoint(id),payment_key text,payload jsonb NOT NULL,PRIMARY KEY(id,payment_key));
CREATE TABLE ranking_contribution(id text REFERENCES checkpoint(id),result_id text,payload jsonb NOT NULL,PRIMARY KEY(id,result_id));
CREATE FUNCTION load(p_id text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,ace_integrated_replay_fixture,pg_temp AS $fn$
 SELECT jsonb_build_object('revision',revision,'payload',payload) FROM checkpoint WHERE id=p_id
$fn$;
CREATE FUNCTION lookup_request(p_id text,p_request_id text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,ace_integrated_replay_fixture,pg_temp AS $fn$
 SELECT jsonb_build_object('revision',revision,'request',request) FROM request_receipt WHERE id=p_id AND request_id=p_request_id
$fn$;
CREATE FUNCTION commit_checkpoint(p_id text,p_expected bigint,p_request_id text,p_request jsonb,p_payload jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,ace_integrated_replay_fixture,pg_temp AS $fn$
DECLARE old checkpoint%ROWTYPE; prior request_receipt%ROWTYPE; n bigint; item jsonb; olditem jsonb; k text; a text;
BEGIN
 IF p_id IS NULL OR p_id !~ '^[a-zA-Z0-9_-]{1,80}$' OR p_request_id IS NULL OR p_request_id !~ '^[a-zA-Z0-9_-]{1,80}$' OR p_expected IS NULL OR p_expected< -1 OR jsonb_typeof(p_request) IS DISTINCT FROM 'object' OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid checkpoint request'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('ace-integrated-replay:'||p_id,0));
 SELECT * INTO prior FROM request_receipt WHERE id=p_id AND request_id=p_request_id;
 IF FOUND THEN
  IF prior.request IS DISTINCT FROM p_request THEN RAISE EXCEPTION 'conflicting request replay'; END IF;
  RETURN jsonb_build_object('status','already_committed','revision',prior.revision);
 END IF;
 SELECT * INTO old FROM checkpoint WHERE id=p_id FOR UPDATE;
 IF coalesce(old.revision,-1)<>p_expected THEN RAISE EXCEPTION 'ACE_REVISION_CONFLICT'; END IF;
 IF p_payload->>'schema' IS DISTINCT FROM 'ace-integrated-persistent-review-v1' OR p_payload->'production_ready' IS DISTINCT FROM 'false'::jsonb OR p_payload->'activation_authorized' IS DISTINCT FROM 'false'::jsonb OR p_payload#>>'{tournament,schema}' IS DISTINCT FROM 'ace-legacy-tournament-replay-review-v1' OR p_payload#>>'{tournament,competition_id}' IS DISTINCT FROM p_payload#>>'{config,competition_id}' THEN RAISE EXCEPTION 'invalid review checkpoint'; END IF;
 IF jsonb_typeof(p_payload->'steps') IS DISTINCT FROM 'array' OR jsonb_typeof(p_payload#>'{tournament,receipts}') IS DISTINCT FROM 'array' OR jsonb_typeof(p_payload#>'{tournament,results}') IS DISTINCT FROM 'array' OR jsonb_typeof(p_payload#>'{tournament,transactions}') IS DISTINCT FROM 'array' OR jsonb_array_length(p_payload->'steps')<>jsonb_array_length(p_payload#>'{tournament,receipts}') THEN RAISE EXCEPTION 'invalid replay inventory'; END IF;
 IF p_expected=-1 THEN
  IF p_request->>'kind' IS DISTINCT FROM 'initialize' OR jsonb_array_length(p_payload->'steps')<>0 OR jsonb_array_length(p_payload#>'{tournament,results}')<>0 OR jsonb_array_length(p_payload#>'{tournament,transactions}')<>0 THEN RAISE EXCEPTION 'invalid initial checkpoint'; END IF;
 ELSE
  IF p_payload->'source' IS DISTINCT FROM old.payload->'source' OR p_payload->'config' IS DISTINCT FROM old.payload->'config' OR p_payload->'initial_ranking' IS DISTINCT FROM old.payload->'initial_ranking' THEN RAISE EXCEPTION 'frozen replay source changed'; END IF;
  IF EXISTS(SELECT 1 FROM jsonb_array_elements(old.payload->'steps') WITH ORDINALITY q(v,i) WHERE q.v IS DISTINCT FROM (p_payload->'steps')->((q.i-1)::integer)) THEN RAISE EXCEPTION 'replay prefix changed'; END IF;
  IF p_request->>'kind'='append' THEN
   IF jsonb_array_length(p_payload->'steps')<>jsonb_array_length(old.payload->'steps')+1 OR old.payload#>>'{tournament,status}'='completed_review' OR p_payload->'ranking' IS DISTINCT FROM old.payload->'ranking' THEN RAISE EXCEPTION 'invalid append transition'; END IF;
  ELSIF p_request->>'kind'='publish' THEN
   IF old.payload#>>'{tournament,status}' IS DISTINCT FROM 'completed_review' OR p_payload->'tournament' IS DISTINCT FROM old.payload->'tournament' OR p_payload->'steps' IS DISTINCT FROM old.payload->'steps' OR jsonb_typeof(p_payload->'ranking') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid publication transition'; END IF;
   IF old.payload->'clock' IS NOT NULL AND old.payload->'clock'<>'null'::jsonb AND (p_payload#>>'{clock,game_second}')::bigint<(old.payload#>>'{clock,game_second}')::bigint THEN RAISE EXCEPTION 'ranking clock rollback'; END IF;
  ELSE RAISE EXCEPTION 'unknown checkpoint transition'; END IF;
 END IF;
 n=p_expected+1;
 INSERT INTO checkpoint VALUES(p_id,n,p_payload) ON CONFLICT(id) DO UPDATE SET revision=EXCLUDED.revision,payload=EXCLUDED.payload;
 -- Append-only normalized indexes. Missing or changed historic entries abort
 -- the entire checkpoint transaction, including any newly inserted rows.
 FOR item IN SELECT value FROM jsonb_array_elements(p_payload#>'{tournament,receipts}') LOOP
  k=item->>'match_id'; SELECT payload INTO olditem FROM match_receipt WHERE id=p_id AND match_id=k;
  IF FOUND AND olditem IS DISTINCT FROM item THEN RAISE EXCEPTION 'match receipt changed'; END IF;
  INSERT INTO match_receipt VALUES(p_id,k,item) ON CONFLICT DO NOTHING;
 END LOOP;
 IF (SELECT count(*) FROM match_receipt WHERE id=p_id)<>jsonb_array_length(p_payload#>'{tournament,receipts}') THEN RAISE EXCEPTION 'match receipt inventory changed'; END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(p_payload#>'{tournament,results}') LOOP
  k=item->>'player_id'; SELECT payload INTO olditem FROM result_receipt WHERE id=p_id AND player_id=k;
  IF FOUND AND olditem IS DISTINCT FROM item THEN RAISE EXCEPTION 'result receipt changed'; END IF;
  INSERT INTO result_receipt VALUES(p_id,k,item) ON CONFLICT DO NOTHING;
 END LOOP;
 IF (SELECT count(*) FROM result_receipt WHERE id=p_id)<>jsonb_array_length(p_payload#>'{tournament,results}') THEN RAISE EXCEPTION 'result receipt inventory changed'; END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(p_payload#>'{tournament,transactions}') LOOP
  k=item->>'idempotency_key';
  IF k IS DISTINCT FROM 'tournament-prize:'||(p_payload#>>'{config,competition_id}')||':'||(item->>'player_id') THEN RAISE EXCEPTION 'invalid prize key'; END IF;
  SELECT payload INTO olditem FROM prize_receipt WHERE id=p_id AND payment_key=k;
  IF FOUND AND olditem IS DISTINCT FROM item THEN RAISE EXCEPTION 'prize receipt changed'; END IF;
  INSERT INTO prize_receipt VALUES(p_id,k,item) ON CONFLICT DO NOTHING;
 END LOOP;
 IF (SELECT count(*) FROM prize_receipt WHERE id=p_id)<>jsonb_array_length(p_payload#>'{tournament,transactions}') THEN RAISE EXCEPTION 'prize receipt inventory changed'; END IF;
 IF jsonb_typeof(p_payload->'ranking')='object' THEN
  IF jsonb_typeof(p_payload#>'{ranking,state,ranking,contributions}') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid ranking inventory'; END IF;
  FOR item IN SELECT value FROM jsonb_array_elements(p_payload#>'{ranking,state,ranking,contributions}') LOOP
   k=item->>'result_id'; SELECT payload INTO olditem FROM ranking_contribution WHERE id=p_id AND result_id=k;
   IF FOUND AND (olditem-'active'-'reason'-'deactivated_day'-'replaced_by_competition'-'replaced_by_result') IS DISTINCT FROM (item-'active'-'reason'-'deactivated_day'-'replaced_by_competition'-'replaced_by_result') THEN RAISE EXCEPTION 'ranking contribution identity changed'; END IF;
   IF olditem->'active'='false'::jsonb AND olditem IS DISTINCT FROM item THEN RAISE EXCEPTION 'inactive contribution changed'; END IF;
   INSERT INTO ranking_contribution VALUES(p_id,k,item) ON CONFLICT(id,result_id) DO UPDATE SET payload=EXCLUDED.payload;
  END LOOP;
  IF (SELECT count(*) FROM ranking_contribution WHERE id=p_id)<>jsonb_array_length(p_payload#>'{ranking,state,ranking,contributions}') THEN RAISE EXCEPTION 'ranking contribution inventory changed'; END IF;
 END IF;
 INSERT INTO request_receipt VALUES(p_id,p_request_id,p_request,n);
 RETURN jsonb_build_object('status','committed','revision',n);
END $fn$;
REVOKE ALL ON SCHEMA ace_integrated_replay_fixture FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA ace_integrated_replay_fixture FROM PUBLIC,ace_review_worker;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ace_integrated_replay_fixture FROM PUBLIC;
GRANT USAGE ON SCHEMA ace_integrated_replay_fixture TO ace_review_worker;
GRANT EXECUTE ON FUNCTION load(text),lookup_request(text,text),commit_checkpoint(text,bigint,text,jsonb,jsonb) TO ace_review_worker;
COMMIT;
