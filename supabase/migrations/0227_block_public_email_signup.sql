-- 0227_block_public_email_signup.sql
--
-- Staff sign in with email + password, so the email provider must be on, and
-- Supabase then accepts email sign-ups from anyone. Customers and drivers
-- register by phone, and staff accounts are created by an administrator, so
-- this Auth hook refuses every public sign-up by email.
-- Enabled by [auth.hook.before_user_created] in config.toml.

create or replace function public.before_user_created_hook(event jsonb)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
begin
  if coalesce(event -> 'user' -> 'app_metadata' ->> 'provider', '') = 'email' then
    return jsonb_build_object('error', jsonb_build_object(
      'http_code', 403,
      'message', 'Email sign-up is not available. Register with your phone number.'
    ));
  end if;
  return '{}'::jsonb;
end;
$$;

revoke all on function public.before_user_created_hook(jsonb) from public, anon, authenticated;
grant execute on function public.before_user_created_hook(jsonb) to supabase_auth_admin;
