-- ============================================================================
-- SafeShift — Migration 0202
-- The details a driver and a vehicle must have before approval.
--
-- Documents and photos were already required (migrations 0192, 0194). A
-- driver could still be approved with no name, no confirmed phone, no
-- licence details or without having accepted the terms, and a vehicle with
-- no year or colour, so customers could not tell who and what was coming.
-- Every one of those is now required, however the driver or the vehicle
-- joined (driver app, fleet owner or console). Each value is given by the
-- driver (or fleet owner); nothing is filled in on their behalf:
--
--   Driver:  full name (first and last), a confirmed phone number, driving
--            licence number, a licence expiry date that has not passed,
--            Terms of Service and Privacy Policy accepted, profile photo.
--   Driver:  also a home city.
--   Vehicle: year, colour, load capacity, plate, photo. Make and model stay
--            optional.
--
--   * private.missing_required_documents reports the missing details next
--     to the missing documents, so the approval check and the checks team's
--     "Missing" list both cover them.
--   * auth.users -> profiles: a confirmed phone (sign-in code, or a later
--     phone change) is copied to the profile with phone_verified. Until now
--     phone_verified was only set when the profile was created, before the
--     first code was confirmed, so it stayed false.
--   * fleet_add_vehicle requires year and colour too.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Confirmed phone numbers reach the profile.
-- ----------------------------------------------------------------------------

create or replace function private.sync_confirmed_phone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.phone is null or new.phone = '' or new.phone_confirmed_at is null then
    return new;
  end if;
  begin
    update public.profiles p
       set phone = '+' || ltrim(new.phone, '+'),
           phone_verified = true
     where p.id = new.id
       and (p.phone is distinct from '+' || ltrim(new.phone, '+') or not p.phone_verified);
  exception when unique_violation then
    -- Another profile holds this number; staff resolve it. Never block auth.
    null;
  end;
  return new;
end;
$$;

revoke all on function private.sync_confirmed_phone() from public, anon, authenticated;

drop trigger if exists trg_auth_users_sync_phone on auth.users;
create trigger trg_auth_users_sync_phone
  after insert or update of phone, phone_confirmed_at on auth.users
  for each row execute function private.sync_confirmed_phone();

-- Existing accounts: mark numbers already confirmed at sign-in, and fill in
-- a missing profile number where no other profile has it.
update public.profiles p
   set phone_verified = true
  from auth.users u
 where u.id = p.id
   and u.phone_confirmed_at is not null
   and not p.phone_verified
   and regexp_replace(coalesce(p.phone, ''), '\D', '', 'g') = regexp_replace(u.phone, '\D', '', 'g');

update public.profiles p
   set phone = '+' || ltrim(u.phone, '+'),
       phone_verified = true
  from auth.users u
 where u.id = p.id
   and u.phone_confirmed_at is not null
   and coalesce(u.phone, '') <> ''
   and p.phone is null
   and not exists (
     select 1 from public.profiles o
      where o.id <> p.id and regexp_replace(coalesce(o.phone, ''), '\D', '', 'g') = regexp_replace(u.phone, '\D', '', 'g'));

-- ----------------------------------------------------------------------------
-- 2. Documents, photos and details required for approval.
-- ----------------------------------------------------------------------------

create or replace function private.missing_required_documents(p_kind text, p_subject uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(x.name order by x.sort, x.name), '{}')
    from (
      -- Catalogue documents (migration 0192).
      select r.name, 2 as sort
        from public.document_requirements(
               p_kind,
               case p_kind
                 when 'driver' then (select d.country_id from public.drivers d where d.id = p_subject)
                 else (select v.country_id from public.vehicles v where v.id = p_subject)
               end) r
       where r.is_required
         and not exists (
           select 1 from public.driver_documents dd
            where p_kind = 'driver' and dd.driver_id = p_subject and dd.document_type_id = r.id and dd.is_current
              and dd.verification_status <> 'rejected' and (dd.expires_at is null or dd.expires_at >= current_date))
         and not exists (
           select 1 from public.vehicle_documents vd
            where p_kind = 'vehicle' and vd.vehicle_id = p_subject and vd.document_type_id = r.id and vd.is_current
              and vd.verification_status <> 'rejected' and (vd.expires_at is null or vd.expires_at >= current_date))

      -- Driver details.
      union all
      select d.name, 1
        from public.profiles p
        join public.drivers dr on dr.id = p.id
        left join auth.users u on u.id = p.id
       cross join lateral (values
         ('Full name (first and last)',
            array_length(regexp_split_to_array(btrim(coalesce(p.full_name, '')), '\s+'), 1) >= 2
            and length(btrim(p.full_name)) >= 5),
         ('Confirmed phone number',
            coalesce(p.phone, '') <> ''
            and (p.phone_verified or (u.phone_confirmed_at is not null and coalesce(u.phone, '') <> ''))),
         ('Home city', dr.home_city_id is not null),
         ('Driving licence number', length(btrim(coalesce(dr.licence_number, ''))) >= 4),
         ('Driving licence expiry date (missing or expired)',
            dr.licence_expiry is not null and dr.licence_expiry >= current_date),
         ('Terms of Service accepted', p.terms_accepted_at is not null),
         ('Privacy Policy accepted', p.privacy_accepted_at is not null),
         ('Profile photo', nullif(btrim(p.avatar_url), '') is not null)
       ) as d(name, ok)
       where p_kind = 'driver' and p.id = p_subject and not d.ok

      -- Vehicle details.
      union all
      select d.name, 1
        from public.vehicles v
       cross join lateral (values
         ('Vehicle year', v.year is not null),
         ('Vehicle colour', length(btrim(coalesce(v.color, ''))) >= 3),
         ('Load capacity', coalesce(v.capacity_kg, 0) > 0),
         ('Plate number', length(btrim(coalesce(v.registration_number, ''))) >= 2),
         ('Vehicle photo', cardinality(coalesce(v.photo_urls, '{}')) > 0)
       ) as d(name, ok)
       where p_kind = 'vehicle' and v.id = p_subject and not d.ok
    ) x;
$$;

revoke all on function private.missing_required_documents(text, uuid) from public, anon, authenticated;

comment on function private.missing_required_documents(text, uuid) is
  'Required documents, photos and details a driver or vehicle still lacks; approval refuses while any are listed (migrations 0192, 0194, 0202).';

-- The approval error now speaks of details, not only documents.
do $$
declare
  v_def text := pg_get_functiondef('public.admin_approve_verification(uuid, text)'::regprocedure);
  v_old text := 'Cannot approve yet. Missing or expired required documents: %';
begin
  if position(v_old in v_def) = 0 then
    raise exception 'admin_approve_verification: expected message not found';
  end if;
  execute replace(v_def, v_old, 'Cannot approve yet. Missing or expired: %');
end;
$$;

-- What the signed-in driver still has to provide, for the driver app.
create or replace function public.driver_verification_missing()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_vehicle uuid;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.drivers d where d.id = v_uid) then
    return jsonb_build_object('driver', '[]'::jsonb, 'vehicle', '[]'::jsonb);
  end if;
  select d.current_vehicle_id into v_vehicle from public.drivers d where d.id = v_uid;
  if v_vehicle is null then
    select v.id into v_vehicle from public.vehicles v
     where v.primary_driver_id = v_uid or v.owner_profile_id = v_uid
     order by v.created_at desc limit 1;
  end if;
  return jsonb_build_object(
    'driver', to_jsonb(private.missing_required_documents('driver', v_uid)),
    'vehicle', case when v_vehicle is null then '["Vehicle"]'::jsonb
                    else to_jsonb(private.missing_required_documents('vehicle', v_vehicle)) end
  );
end;
$$;

revoke all on function public.driver_verification_missing() from public, anon;
grant execute on function public.driver_verification_missing() to authenticated;

-- ----------------------------------------------------------------------------
-- 3. Fleet vehicles: the same details at the door.
-- ----------------------------------------------------------------------------

do $$
declare
  v_def text := pg_get_functiondef(
    'public.fleet_add_vehicle(uuid, uuid, text, numeric, uuid, uuid, smallint, text, numeric, uuid)'::regprocedure);
  v_anchor text := '  if p_capacity_kg is null or p_capacity_kg <= 0 then';
begin
  if position(v_anchor in v_def) = 0 then
    raise exception 'fleet_add_vehicle: expected capacity check not found';
  end if;
  execute replace(v_def, v_anchor,
'  if p_model is not null and not exists (select 1 from public.vehicle_models m where m.id = p_model and m.make_id = p_make) then
    raise exception ''The model does not belong to the chosen make'' using errcode = ''22023'';
  end if;
  if p_year is null or p_year < 1950 or p_year > extract(year from current_date)::int + 1 then
    raise exception ''Enter the year the vehicle was made'' using errcode = ''22023'';
  end if;
  if length(btrim(coalesce(p_color, ''''))) < 3 then
    raise exception ''Enter the vehicle colour'' using errcode = ''22023'';
  end if;
' || v_anchor);
end;
$$;
