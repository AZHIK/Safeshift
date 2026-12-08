-- ==========================================================================
-- Make pricing immutability depend on the JWT role when one is present.
--
-- Direct migrations and seed scripts run without JWT claims as postgres and
-- remain trusted. A PostgREST request, including an authenticated admin
-- request, must not inherit that bypass merely because the table owner is
-- postgres.
-- ==========================================================================

create or replace function private.enforce_published_immutability()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_published timestamptz;
  v_version_id uuid;
  v_claim_role text := coalesce(auth.role(), '');
  v_is_service boolean;
  v_publishing boolean;
begin
  v_is_service := v_claim_role = 'service_role'
                  or (v_claim_role = '' and current_user in ('postgres', 'supabase_admin', 'service_role'));
  v_publishing := coalesce(current_setting('safeshift.publish_context', true), '') = 'on';

  if tg_table_name = 'pricing_plan_versions' then
    if tg_op = 'DELETE' then
      if old.published_at is not null and not v_is_service then
        raise exception 'published pricing plan version % cannot be deleted', old.id
          using errcode = '42501';
      end if;
      return old;
    end if;

    if old.published_at is null then
      return new;
    end if;

    if v_is_service then
      return new;
    end if;

    if v_publishing
       and old.superseded_by_version_id is null
       and new.superseded_by_version_id is not null
       and new.effective_to is not null
       and new.id = old.id
       and new.pricing_plan_id = old.pricing_plan_id
       and new.version_number = old.version_number
       and new.currency_code = old.currency_code
       and new.effective_from = old.effective_from
       and new.published_at = old.published_at
       and new.published_by is not distinct from old.published_by
       and new.regulated_tariff_id is not distinct from old.regulated_tariff_id
       and new.notes is not distinct from old.notes
       and new.created_at = old.created_at
    then
      return new;
    end if;

    raise exception 'published pricing plan version % is immutable', old.id
      using errcode = '42501';
  end if;

  v_version_id := coalesce(
    (to_jsonb(new) ->> 'pricing_plan_version_id')::uuid,
    (to_jsonb(old) ->> 'pricing_plan_version_id')::uuid
  );

  select v.published_at into v_published
    from public.pricing_plan_versions v
   where v.id = v_version_id;

  if v_published is not null and not v_is_service then
    raise exception '% rows of published version % are immutable', tg_table_name, v_version_id
      using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
