-- ============================================================================
-- SafeShift — Migration 0215
-- A phone or email somebody typed never blocks the person who owns it.
--
-- Drivers now type the contact they did not sign in with: an email after a
-- phone sign-in, a phone number after a Google sign-in. Both are unique on
-- profiles, so an unconfirmed entry could stop its real owner (often the
-- same driver, trying the other sign-in) from creating an account.
--
--   1. A new account with a confirmed or Google/Apple email takes the email
--      over from a profile that only typed it and keeps a phone number.
--   2. A phone number confirmed by SMS is taken over the same way from a
--      profile that only typed it and keeps an email.
--   3. Changing a phone or email by hand clears its verified mark.
-- ============================================================================

do $$
declare
  v_def text := pg_get_functiondef('public.handle_new_user()'::regprocedure);
  v_old text := '  insert into public.profiles (';
begin
  if position(v_old in v_def) = 0 then
    raise exception 'handle_new_user: profile insert not found';
  end if;
  execute replace(v_def, v_old, $new$  if new.email is not null
     and (new.email_confirmed_at is not null
          or coalesce(new.raw_app_meta_data ->> 'provider', '') in ('google', 'apple')) then
    update public.profiles p
       set email = null
     where lower(p.email) = lower(new.email)
       and p.id <> new.id
       and not p.email_verified
       and p.phone is not null;
  end if;

$new$ || v_old);
end;
$$;

-- As in migration 0202, plus taking the number over.
create or replace function private.sync_confirmed_phone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text := '+' || ltrim(new.phone, '+');
begin
  if new.phone is null or new.phone = '' or new.phone_confirmed_at is null then
    return new;
  end if;
  begin
    update public.profiles p
       set phone = null
     where p.phone = v_phone and p.id <> new.id and not p.phone_verified and p.email is not null;
    update public.profiles p
       set phone = v_phone,
           phone_verified = true
     where p.id = new.id
       and (p.phone is distinct from v_phone or not p.phone_verified);
  exception when unique_violation then
    -- Another profile holds this number; staff resolve it. Never block auth.
    null;
  end;
  return new;
end;
$$;

create or replace function private.clear_changed_contact_verification()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role')
     or coalesce(auth.role(), '') = 'service_role' then
    return new;
  end if;
  if new.phone is distinct from old.phone then
    new.phone_verified := false;
  end if;
  if new.email is distinct from old.email then
    new.email_verified := false;
  end if;
  return new;
end;
$$;

revoke all on function private.clear_changed_contact_verification() from public, anon, authenticated;

create trigger trg_profiles_clear_contact_verification
  before update of phone, email on public.profiles
  for each row execute function private.clear_changed_contact_verification();
