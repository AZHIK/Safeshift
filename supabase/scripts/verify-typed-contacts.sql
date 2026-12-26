-- Verifies 0215_typed_contacts_never_block_owner.sql and
-- 0216_email_verification_and_own_name.sql, inside a transaction
-- that is always rolled back.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/scripts/verify-typed-contacts.sql

begin;

create function pg_temp.sign_up(p_email text, p_phone text, p_provider text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (instance_id, id, aud, role, email, phone, phone_confirmed_at, raw_app_meta_data,
    created_at, updated_at, confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', p_email, p_phone,
    null, jsonb_build_object('provider', p_provider), now(), now(), '', '', '', '');
  if p_phone is not null then
    update auth.users set phone_confirmed_at = now() where id = v_id;
  end if;
  return v_id;
end $$;

-- An OTP driver types an email; a Google driver types a phone number.
do $$
begin
  perform set_config('t.otp', pg_temp.sign_up(null, '255700021501', 'phone')::text, true);
  perform set_config('t.google', pg_temp.sign_up('verify-0215-g@example.com', null, 'google')::text, true);
  if (select (phone, phone_verified) from public.profiles where id = current_setting('t.otp')::uuid)
     is distinct from row('+255700021501'::text, true) then
    raise exception 'CHECK 1: the OTP phone is captured as verified';
  end if;
end $$;

set local role authenticated;
select null from set_config('request.jwt.claims', json_build_object('sub', current_setting('t.otp'), 'role', 'authenticated')::text, true);
update public.profiles set email = 'verify-0215-typed@example.com' where id = current_setting('t.otp')::uuid;
select null from set_config('request.jwt.claims', json_build_object('sub', current_setting('t.google'), 'role', 'authenticated')::text, true);
update public.profiles set phone = '+255700021502' where id = current_setting('t.google')::uuid;
reset role;
select null from set_config('request.jwt.claims', '', true);

do $$
declare
  v_new uuid;
begin
  if not exists (select 1 from public.profiles where id = current_setting('t.otp')::uuid
                  and email = 'verify-0215-typed@example.com' and not email_verified and phone_verified)
     or not exists (select 1 from public.profiles where id = current_setting('t.google')::uuid
                  and phone = '+255700021502' and not phone_verified) then
    raise exception 'CHECK 2: typed contacts are saved as unverified';
  end if;
  v_new := pg_temp.sign_up('verify-0215-typed@example.com', null, 'google');
  if not exists (select 1 from public.profiles where id = v_new and email = 'verify-0215-typed@example.com') then
    raise exception 'CHECK 3: the owner of a typed email can sign in with Google';
  end if;
  v_new := pg_temp.sign_up(null, '255700021502', 'phone');
  if not exists (select 1 from public.profiles where id = v_new and phone = '+255700021502' and phone_verified) then
    raise exception 'CHECK 4: the owner of a typed phone number gets it on sign-in';
  end if;
  v_new := pg_temp.sign_up(null, '255700021503', 'phone');
end $$;

-- A verified contact loses its mark when changed by hand.
set local role authenticated;
select null from set_config('request.jwt.claims', json_build_object('sub', current_setting('t.otp'), 'role', 'authenticated')::text, true);
update public.profiles set phone = '+255700021509' where id = current_setting('t.otp')::uuid;
reset role;
do $$
begin
  if (select phone_verified from public.profiles where id = current_setting('t.otp')::uuid) then
    raise exception 'CHECK 5: a changed phone number is no longer verified';
  end if;
end $$;

-- 0216: confirming an email marks the profile, and an entered name stays.
select null from set_config('request.jwt.claims', '', true);
update auth.users set email = 'verify-0216@example.com', email_confirmed_at = now() where id = current_setting('t.otp')::uuid;
set local role authenticated;
select null from set_config('request.jwt.claims', json_build_object('sub', current_setting('t.otp'), 'role', 'authenticated')::text, true);
select public.ensure_my_profile('driver', 'First Name');
update public.profiles set full_name = 'Entered Name' where id = current_setting('t.otp')::uuid;
select public.ensure_my_profile('driver', 'Google Name');
reset role;
do $$
begin
  if (select (email, email_verified, full_name) from public.profiles where id = current_setting('t.otp')::uuid)
     is distinct from row('verify-0216@example.com'::text, true, 'Entered Name'::text) then
    raise exception 'CHECK 6: a confirmed email is marked verified and the entered name stays';
  end if;
end $$;

\echo 'TYPED CONTACTS: ALL CHECKS PASSED'
rollback;
