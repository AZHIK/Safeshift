-- ============================================================================
-- SafeShift — Migration 0216
-- Confirmed emails reach the profile, and a name somebody entered stays.
--
--   1. profiles.email_verified follows the sign-in account, as
--      phone_verified does (migrations 0202 and 0215). It was only set when
--      the profile was created, before the email was confirmed.
--   2. ensure_my_profile runs at every start of the apps and replaced the
--      name with the one from Google. It now only fills in a missing name.
-- ============================================================================

create or replace function private.sync_confirmed_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(new.email, '') = '' or new.email_confirmed_at is null then
    return new;
  end if;
  begin
    -- Taken over from a profile that only typed it, as in migration 0215.
    update public.profiles p
       set email = null
     where lower(p.email) = lower(new.email) and p.id <> new.id
       and not p.email_verified and p.phone is not null;
    update public.profiles p
       set email = new.email,
           email_verified = true
     where p.id = new.id
       and (p.email is distinct from new.email or not p.email_verified);
  exception when unique_violation then
    -- Another profile holds this email; staff resolve it. Never block auth.
    null;
  end;
  return new;
end;
$$;

revoke all on function private.sync_confirmed_email() from public, anon, authenticated;

create trigger trg_auth_users_sync_email
  after insert or update of email, email_confirmed_at on auth.users
  for each row execute function private.sync_confirmed_email();

update public.profiles p
   set email_verified = true
  from auth.users u
 where u.id = p.id
   and u.email_confirmed_at is not null
   and not p.email_verified
   and lower(p.email) = lower(u.email);

do $$
declare
  v_def text := pg_get_functiondef('public.ensure_my_profile(text, text)'::regprocedure);
  v_old text := $q$coalesce(nullif(btrim(p_full_name), ''), nullif(btrim(full_name), ''))$q$;
begin
  if position(v_old in v_def) = 0 then
    raise exception 'ensure_my_profile: name assignment not found';
  end if;
  execute replace(v_def, v_old, $q$coalesce(nullif(btrim(full_name), ''), nullif(btrim(p_full_name), ''))$q$);
end;
$$;
