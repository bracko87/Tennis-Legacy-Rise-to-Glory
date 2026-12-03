-- N03-N isolated version pinning, after N03-H. Not a production migration.
-- Require a drained installation for this protocol change; never guess old job versions.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs) OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled)
 THEN RAISE EXCEPTION 'Version protocol requires a fresh disabled review installation'; END IF;
END $$;
ALTER TABLE ace_doubles_review_private.control ADD COLUMN profile_model text NOT NULL DEFAULT 'd02-experimental-1' CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN profile_model text NOT NULL CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN profile_model text CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
CREATE FUNCTION ace_doubles_review_private.pin_model_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  SELECT profile_model INTO STRICT NEW.profile_model FROM ace_doubles_review_private.control WHERE id FOR SHARE;
 ELSE
  IF NEW.profile_model IS DISTINCT FROM OLD.profile_model THEN RAISE EXCEPTION 'Reserved model is immutable'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER pin_doubles_model BEFORE INSERT OR UPDATE OF profile_model ON ace_doubles_review_private.jobs FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.pin_model_v1();
CREATE FUNCTION public.ace_doubles_claim_versioned_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j jsonb;model text;
BEGIN
 j:=public.ace_doubles_claim_candidate_v1();
 IF j IS NULL THEN RETURN NULL; END IF;
 SELECT profile_model INTO STRICT model FROM ace_doubles_review_private.jobs WHERE match_id=(j->>'match_id')::uuid;
 RETURN j||jsonb_build_object('profile_model',model);
END $$;
CREATE FUNCTION public.ace_doubles_commit_versioned_candidate_v1(p_match_id uuid,p_token uuid,p_profile_model text,p_archive jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF p_profile_model IS DISTINCT FROM j.profile_model THEN RAISE EXCEPTION 'Reserved model mismatch'; END IF;
 res:=public.ace_doubles_commit_candidate_v1(p_match_id,p_token,p_archive);
 UPDATE ace_doubles_review_private.archives SET profile_model=j.profile_model WHERE match_id=p_match_id;
 RETURN res;
END $$;
CREATE FUNCTION ace_doubles_review_private.protect_archive_model_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF OLD.profile_model IS NOT NULL AND NEW.profile_model IS DISTINCT FROM OLD.profile_model THEN RAISE EXCEPTION 'Archived model is immutable'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER protect_doubles_archive_model BEFORE UPDATE OF profile_model ON ace_doubles_review_private.archives FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.protect_archive_model_v1();
REVOKE ALL ON FUNCTION ace_doubles_review_private.pin_model_v1(),ace_doubles_review_private.protect_archive_model_v1(),public.ace_doubles_claim_versioned_candidate_v1(),public.ace_doubles_commit_versioned_candidate_v1(uuid,uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_claim_versioned_candidate_v1(),public.ace_doubles_commit_versioned_candidate_v1(uuid,uuid,text,jsonb) TO service_role;
REVOKE EXECUTE ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb) FROM service_role;
