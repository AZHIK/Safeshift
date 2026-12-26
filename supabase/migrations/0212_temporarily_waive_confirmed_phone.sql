-- ============================================================================
-- SafeShift — Migration 0212
-- TEMPORARY: a driver can be approved without a confirmed phone number.
--
-- Migration 0202 made 'Confirmed phone number' one of the details approval
-- needs. It is waived for now; every other requirement still applies, and
-- profiles.phone_verified keeps recording the true state.
--
-- To require it again: in a new migration, recreate
-- private.missing_required_documents as written in migration 0202.
-- ============================================================================

do $$
declare
  v_def text := pg_get_functiondef('private.missing_required_documents(text, uuid)'::regprocedure);
  v_old text := $row$         ('Confirmed phone number',
            coalesce(p.phone, '') <> ''
            and (p.phone_verified or (u.phone_confirmed_at is not null and coalesce(u.phone, '') <> ''))),
$row$;
begin
  if position(v_old in v_def) = 0 then
    raise exception 'missing_required_documents: confirmed phone check not found';
  end if;
  execute replace(v_def, v_old, '');
end;
$$;
