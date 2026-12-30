-- 0226_triggers_reach_private_schema.sql
--
-- These trigger functions run as the caller but call helpers in the private
-- schema, which apps cannot reach. Every direct write by an app failed with
-- "permission denied for schema private": nobody could save an emergency
-- contact, and the same check guards the phone numbers of fleets, business
-- accounts, job recipients and stops.

alter function private.enforce_phone_column() security definer;
alter function private.prevent_time_multiplier_overlap() security definer;

-- Changing a rate row of a published version was rightly refused, but with
-- the same wrong message. This function must keep running as the caller (it
-- checks who that is), so the helper is called only inside
-- admin_edit_unused_pricing_version(), which can reach it.
do $$
declare
  v_def text := pg_get_functiondef('private.enforce_published_immutability()'::regprocedure);
  v_old text := $old$    if v_editing is null
       or v_editing <> v_version_id
       or private.pricing_version_is_used(v_version_id)
    then
      raise exception '% rows of published version % are immutable', tg_table_name, v_version_id
        using errcode = '42501';
    end if;$old$;
  v_new text := $new$    if v_editing is null or v_editing <> v_version_id then
      raise exception '% rows of published version % are immutable', tg_table_name, v_version_id
        using errcode = '42501';
    end if;
    if private.pricing_version_is_used(v_version_id) then
      raise exception '% rows of published version % are immutable', tg_table_name, v_version_id
        using errcode = '42501';
    end if;$new$;
begin
  if position(v_old in v_def) = 0 then
    raise exception 'enforce_published_immutability: usage check not found';
  end if;
  execute replace(v_def, v_old, v_new);
end $$;
