-- Reference snapshot of verified live function. Not an automatic migration.
CREATE OR REPLACE FUNCTION public.process_national_association_lifecycle_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_cfg public.national_team_config%rowtype;
  v_day integer:=public.national_team_current_abs_day_v1();
  v_season integer:=public.national_team_current_season_v1();
  v_jan1 integer:=public.game_day_absolute_v1(public.national_team_current_season_v1(),1,1);
  v_jan20 integer:=public.game_day_absolute_v1(public.national_team_current_season_v1(),1,20);
  v_jan31 integer:=public.game_day_absolute_v1(public.national_team_current_season_v1(),1,31);
  v_open integer:=0;
  v_suspended integer:=0;
  v_transitioned integer:=0;
  v_vacated integer:=0;
  a record;
  e record;
  t record;
  v_fund_id uuid;
  v_election_id uuid;
  v_deadline_label text;
         v_e public.national_captain_elections%rowtype;
begin
  select * into v_cfg from public.national_team_config where id=1;


    -- Winter Nations: automatic campaign activation

    IF public.studio_free_association_activation_v1()
    THEN
        FOR a IN
            SELECT na.id
            FROM public.national_associations na
            WHERE na.activated_game_day IS NULL
              AND na.status IN (
                  'inactive',
                  'activation_funding'
              )
              AND EXISTS (
                  SELECT 1
                  FROM public.national_association_memberships m
                  JOIN public.players p
                      ON p.id = m.player_id
                  JOIN auth.users u
                      ON u.id = m.user_id
                  WHERE m.association_id = na.id
                    AND m.status = 'active'
                    AND m.captain_eligible = true
                    AND p.owner_user_id = m.user_id
                    AND p.player_type = 'human'
                    AND p.moderation_status
                        IS DISTINCT FROM 'rejected'
                    AND p.country_code = na.country_code
                    AND p.world = na.world
                    AND u.is_anonymous IS NOT TRUE
              )
            ORDER BY na.id
        LOOP

            IF public.maybe_activate_national_association_v1(a.id)
            THEN

                PERFORM public.assign_national_association_bottom_entry_v1(
                    a.id,
                    v_season,
                    'new_association'
                );

                PERFORM public.ensure_national_captain_election_v1(
                    a.id,
                    v_season
                );

            END IF;

        END LOOP;
    END IF;



    -- Winter Nations: 30 real days inactivity protection

    UPDATE public.national_association_memberships m
    SET status = 'inactive',
        captain_eligible = false,
        left_game_day = v_day,
        left_at = now()
    FROM auth.users u
    LEFT JOIN
        control_center_private.tennis_active_player_presence_v1 presence
        ON presence.user_id = u.id
    WHERE m.user_id = u.id
      AND m.status = 'active'
      AND NOT EXISTS (
            SELECT 1
            FROM private.tennis_four_auto_accounts_v1 auto
            WHERE auto.owner_user_id = m.user_id
              AND auto.enabled = true
        )
        AND GREATEST(
          presence.last_activity_at,
          u.last_sign_in_at,
          u.created_at,
          m.joined_at
      ) <= now() - interval '720 hours';

    

  update public.national_captain_terms
  set status='completed'
  where status='active'
    and term_end_game_day<v_day;

  for a in
    select id,activated_season,status
    from public.national_associations
    where activated_game_day is not null
      and activated_season<v_season
      and status in ('active','renewal_required','suspended')
  loop
    perform public.carry_forward_national_captain_v1(a.id,v_season);
  end loop;

  for t in
    select term.*
    from public.national_captain_terms term
    left join public.national_association_memberships m
      on m.id=term.membership_id
     and m.status='active'
    left join public.players p
      on p.id=term.player_id
    where term.status='active'
      and term.season_number=v_season
      and (
        m.id is null
        or p.id is null
        or p.owner_user_id is distinct from term.user_id
        or p.player_type<>'human'
        or p.moderation_status='rejected'
      )
  loop
    update public.national_captain_terms
    set status='vacated',
        term_end_game_day=greatest(term_start_game_day,v_day)
    where id=t.id;

    perform public.national_team_record_event_v1(
      t.association_id,
      'captain_became_inactive',
      jsonb_build_object('player_id',t.player_id,'term_id',t.id),
      v_season
    );

    perform public.notify_national_association_members_v1(
      t.association_id,
      'national.captain.vacancy',
      'National captain is no longer active',
      'The previous captain is no longer eligible. Candidate registration for a replacement election is now open.',
      '/game/national-team?tab=elections',
      format('national-captain-inactive:%s:%s',t.association_id,v_day),
      jsonb_build_object('player_id',t.player_id,'reason','captain_inactive')
    );

    perform public.open_national_captain_election_v2(
      t.association_id,v_season,'special','captain_inactive',v_day,v_day+20
    );
    v_vacated:=v_vacated+1;
  end loop;

  for a in
    select *
    from public.national_associations
    where activated_game_day is not null
      and activated_season<v_season
      and status in ('active','renewal_required','suspended')
  loop
    insert into public.national_association_funds(
      association_id,fund_type,season_number,target_amount,contributed_amount,
      status,opens_game_day,deadline_game_day
    )
    values(
      a.id,'season_renewal',v_season,v_cfg.renewal_cost,0,
      'open',v_jan1,v_jan31
    )
    on conflict do nothing
    returning id into v_fund_id;

    if v_fund_id is not null then
      v_open:=v_open+1;

      if a.status='active' then
        update public.national_associations
        set status='renewal_required',updated_at=now()
        where id=a.id;
      end if;

      perform public.national_team_record_event_v1(
        a.id,
        'season_renewal_opened',
        jsonb_build_object(
          'season_number',v_season,
          'renewal_cost',v_cfg.renewal_cost,
          'deadline_game_day',v_jan31
        ),
        v_season
      );

      if v_day<=v_jan31 then
        perform public.notify_national_association_members_v1(
          a.id,
          'national.association.renewal',
          'National association renewal is open',
          format('Season %s renewal requires %s community coins by 31 January. If it is not completed, the association becomes inactive from 1 February.',v_season,v_cfg.renewal_cost),
          '/game/national-team?tab=overview',
          format('national-renewal-open:%s:%s',a.id,v_season),
          jsonb_build_object('season_number',v_season,'renewal_cost',v_cfg.renewal_cost,'deadline_game_day',v_jan31)
        );
      end if;

      v_fund_id:=null;
    end if;
  end loop;

  -- Annual election process begins on 1 January with candidate registration.
  if v_day>=v_jan1 then
    for a in
      select id
      from public.national_associations
      where activated_game_day is not null
        and activated_season<v_season
        and status in ('active','renewal_required','suspended')
    loop
      if not exists(
        select 1
        from public.national_captain_elections ce
        where ce.association_id=a.id
          and ce.season_number=v_season
          and ce.election_kind='annual'
      )
      and not exists(
        select 1
        from public.national_captain_terms ct
        where ct.association_id=a.id
          and ct.status='active'
          and ct.term_kind='elected'
          and ct.term_start_game_day>=v_jan1
      ) then
        v_election_id:=public.open_national_captain_election_v2(
          a.id,
          v_season,
          'annual',
          'annual_january_election',
          case when v_day<=v_jan20 then v_jan1 else v_day end,
          case when v_day<=v_jan20 then v_jan20 else v_day+20 end
        );
      end if;
    end loop;
  end if;

  if v_day>v_jan31 then
    for a in
      select na.id,na.status,f.id fund_id
      from public.national_associations na
      join public.national_association_funds f
        on f.association_id=na.id
       and f.fund_type='season_renewal'
       and f.season_number=v_season
      where na.activated_game_day is not null
        and f.status='open'
    loop
      update public.national_association_funds
      set status='expired',updated_at=now()
      where id=a.fund_id;

      update public.national_associations
      set status='suspended',updated_at=now()
      where id=a.id;

      update public.national_team_division_entries
      set status='withdrawn',updated_at=now()
      where association_id=a.id
        and season_number=v_season
        and status='active';

      perform public.national_team_record_event_v1(
        a.id,
        'season_renewal_failed',
        jsonb_build_object('season_number',v_season,'deadline_game_day',v_jan31),
        v_season
      );

      perform public.notify_national_association_members_v1(
        a.id,
        'national.association.renewal',
        'National association is inactive',
        'The January renewal was not completed before 1 February. The association has lost its sporting place and must re-enter through the lower competition structure when renewed.',
        '/game/national-team?tab=overview',
        format('national-renewal-failed:%s:%s',a.id,v_season),
        jsonb_build_object('season_number',v_season,'status','suspended')
      );

      v_suspended:=v_suspended+1;
    end loop;

    perform public.prepare_national_team_division_entries_v1(v_season);
  end if;

  -- Three-stage election lifecycle:
  -- candidate_registration -> voting -> runoff (only if needed).
  for e in
    select *
    from public.national_captain_elections
    where status in ('candidate_registration','campaign','voting','runoff')
  loop
    select * into v_e
         from public.national_captain_elections
         where id=e.id
         for update;

         if not found then
             continue;
         end if;

         e := v_e;


    -- Winter Nations: prevent empty captain elections

    IF e.status IN ('candidate_registration','campaign')
       AND v_day > e.registration_end_game_day THEN

        -- Withdraw candidates who are no longer eligible.

        UPDATE public.national_captain_candidates c
        SET status = 'withdrawn'
        WHERE c.election_id = e.id
          AND c.status = 'active'
          AND NOT EXISTS (
              SELECT 1
              FROM public.national_association_memberships m
              JOIN public.players p
                  ON p.id = m.player_id
              JOIN public.national_associations na
                  ON na.id = m.association_id
              WHERE m.id = c.membership_id
                AND m.association_id = e.association_id
                AND m.user_id = c.user_id
                AND m.player_id = c.player_id
                AND m.status = 'active'
                AND m.captain_eligible = true
                AND p.owner_user_id = c.user_id
                AND p.player_type = 'human'
                AND p.moderation_status
                    IS DISTINCT FROM 'rejected'
                AND p.country_code = na.country_code
                AND p.world = na.world
          );

        IF NOT EXISTS (
            SELECT 1
            FROM public.national_captain_candidates c
            WHERE c.election_id = e.id
              AND c.status = 'active'
        ) THEN

            IF EXISTS (
                SELECT 1
                FROM public.national_association_memberships m
                JOIN public.players p
                    ON p.id = m.player_id
                JOIN public.national_associations na
                    ON na.id = m.association_id
                WHERE m.association_id = e.association_id
                  AND m.status = 'active'
                  AND m.captain_eligible = true
                  AND m.user_id IS NOT NULL
                  AND p.owner_user_id = m.user_id
                  AND p.player_type = 'human'
                  AND p.moderation_status
                      IS DISTINCT FROM 'rejected'
                  AND p.country_code = na.country_code
                  AND p.world = na.world
                  AND na.dormant_since IS NULL
            ) THEN

                UPDATE public.national_captain_elections
                SET status = 'candidate_registration',
                    registration_start_game_day = v_day,
                    registration_end_game_day = v_day + 9,
                    campaign_end_game_day = v_day + 9,
                    voting_start_game_day = v_day + 10,
                    voting_end_game_day = v_day + 20,
                    updated_at = now()
                WHERE id = e.id;

                PERFORM public.national_team_record_event_v1(
                    e.association_id,
                    'captain_registration_extended',
                    jsonb_build_object(
                        'election_id',e.id,
                        'reason','no_eligible_candidates',
                        'registration_end_game_day',v_day+9
                    ),
                    e.season_number
                );

            ELSE

                UPDATE public.national_captain_elections
                SET status = 'cancelled',
                    runoff_registration_open = false,
                    updated_at = now()
                WHERE id = e.id;

            END IF;

            v_transitioned := v_transitioned + 1;

            CONTINUE;

        END IF;

    END IF;



         if (
        v_e.status = 'candidate_registration'
        AND v_day > v_e.registration_end_game_day
        AND (
            SELECT count(*)
            FROM public.national_captain_candidates c
            WHERE c.election_id = v_e.id
            AND c.status = 'active'
        ) = 1
        AND EXISTS (
            SELECT 1
            FROM public.national_captain_candidates c
            JOIN public.national_association_memberships m
                ON m.id = c.membership_id
            JOIN public.players p
                ON p.id = c.player_id
            JOIN public.national_associations na_election
                ON na_election.id = v_e.association_id
            WHERE c.election_id = v_e.id
            AND c.status = 'active'
            AND m.status = 'active'
            AND m.captain_eligible = true
            AND m.association_id = v_e.association_id
            AND m.user_id = c.user_id
            AND m.player_id = c.player_id
            AND p.owner_user_id = c.user_id
            AND p.player_type = 'human'
            AND p.moderation_status IS DISTINCT FROM 'rejected'
            AND p.country_code = na_election.country_code
            AND p.world = na_election.world
        )
    ) then

             perform public.resolve_national_captain_election_v1(
                 v_e.id
             );

             if exists (
                 select 1
                 from public.national_captain_elections
                 where id=v_e.id
                 and status='completed'
             ) then
                 v_transitioned:=v_transitioned+1;
                 continue;
             end if;

         end if;

         if e.status='candidate_registration' and v_day>e.registration_end_game_day then
      update public.national_captain_elections
      set status='voting',
          voting_start_game_day=coalesce(voting_start_game_day,e.registration_end_game_day+1),
          updated_at=now()
      where id=e.id;

      select format('Season %s · %s %s',g.season,g.day,
                    (array['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'])[g.month])
      into v_deadline_label
      from public.absolute_game_day_v1(e.voting_end_game_day) g;

      perform public.notify_national_association_members_v1(
        e.association_id,
        'national.captain.election',
        'National captain election — voting is open',
        format(
          'Voting is open until %s. As an active association member, you may cast exactly one final vote in this round for any registered candidate.',
          coalesce(v_deadline_label,'the election deadline')
        ),
        '/game/national-team?tab=elections',
        format('national-election-voting:%s:%s',e.id,e.current_round),
        jsonb_build_object(
          'election_id',e.id,
          'phase','voting',
          'round',e.current_round,
          'voting_start_game_day',coalesce(e.voting_start_game_day,e.registration_end_game_day+1),
          'voting_end_game_day',e.voting_end_game_day,
          'voting_deadline_label',v_deadline_label,
          'one_vote_per_round',true,
          'vote_is_final',true,
          'notification_category','national_team',
          'notification_label','Captain election',
          'action_url','/game/national-team?tab=elections'
        )
      );

      v_transitioned:=v_transitioned+1;
    elsif e.status='campaign' then
      update public.national_captain_elections
      set status='voting',
          voting_start_game_day=coalesce(voting_start_game_day,v_day),
          updated_at=now()
      where id=e.id;
      v_transitioned:=v_transitioned+1;
    elsif e.status='voting' and v_day>e.voting_end_game_day then
      perform public.resolve_national_captain_election_v1(e.id);
      v_transitioned:=v_transitioned+1;
    elsif e.status='runoff'
      and e.runoff_end_game_day is not null
      and v_day>e.runoff_end_game_day then
      perform public.resolve_national_captain_election_v1(e.id);
      v_transitioned:=v_transitioned+1;
    end if;
  end loop;

  return jsonb_build_object(
    'game_day',v_day,
    'season',v_season,
    'renewal_funds_opened',v_open,
    'associations_suspended',v_suspended,
    'captain_vacancies',v_vacated,
    'election_transitions',v_transitioned
  );
end;
$function$
;
