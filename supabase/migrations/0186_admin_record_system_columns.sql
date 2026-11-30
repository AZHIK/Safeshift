-- ============================================================================
-- SafeShift — Migration 0186
-- System-filled columns in the admin record editor.
--
-- Timestamps of events (created_at, updated_at, verified_at, completed_at…),
-- the staff member who did something (created_by, verified_by…), counters
-- and tokens made by a default function are filled by the database or by the
-- workflow that owns them. The record editor:
--   * reports them (admin_record_columns.is_system) so forms leave them out;
--   * ignores them when inserting or updating, so a raw edit cannot forge an
--     audit trail or a workflow's outcome;
--   * fills the creator (created_by and the like) and updated_at/updated_by
--     itself, as the workflows do.
-- Planned times an operator sets (starts_at, expires_at, launched_at…) stay
-- editable.
-- ============================================================================

-- Times an operator plans or records by hand, not the moment of an event.
create or replace function private.record_settable_time(p_column text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_column in ('starts_at', 'ends_at', 'expires_at', 'scheduled_at', 'due_at', 'occurred_at', 'launched_at');
$$;

-- Columns naming the account that created a row: filled with the caller.
create or replace function private.record_creator_column(p_column text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_column in ('created_by', 'opened_by', 'requested_by', 'reported_by', 'raised_by',
                      'initiated_by', 'generated_by', 'uploaded_by', 'issued_by');
$$;

create or replace function private.record_column_is_system(p_oid oid, p_attnum smallint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select a.attgenerated <> ''
      or a.attidentity <> ''
      or (not private.record_settable_time(a.attname::text) and (
           a.attname::text like '%\_at' escape '\'
        or a.attname::text like '%\_by' escape '\'
        -- A default made by a function or the clock (a sequence, a token,
        -- now()), as opposed to a literal starting value such as 0 or 'draft'.
        or coalesce(pg_get_expr(d.adbin, d.adrelid) ~* '(\(|^current_(date|timestamp|time|user)$|^localtimestamp$)', false)
      ))
  from pg_attribute a
  left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
  where a.attrelid = p_oid and a.attnum = p_attnum;
$$;

revoke all on function private.record_settable_time(text) from public, anon, authenticated;
revoke all on function private.record_creator_column(text) from public, anon, authenticated;
revoke all on function private.record_column_is_system(oid, smallint) from public, anon, authenticated;

-- A key the caller types (a code, a composite key) is never system-filled
-- just because of its name or a default: only when it has a default.
create or replace function private.record_writable_columns(p_oid oid, p_keys text[])
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(a.attname::text order by a.attnum), '{}')
  from pg_attribute a
  where a.attrelid = p_oid and a.attnum > 0 and not a.attisdropped
    and a.attgenerated = '' and a.attname::text = any (p_keys)
    and (not private.record_column_is_system(p_oid, a.attnum)
         or (a.attname::text = any (private.record_pk_columns(p_oid)) and not a.atthasdef and a.attidentity = ''));
$$;

revoke all on function private.record_writable_columns(oid, text[]) from public, anon, authenticated;

-- Values the editor fills itself, for the columns the table has: on insert
-- the creator, plus any required system column that has no default (the
-- caller for a "who", the current time for a "when"); on update the time
-- and the editor.
create or replace function private.record_auto_values(p_oid oid, p_action text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(a.attname::text,
           case when a.atttypid = 'uuid'::regtype then to_jsonb(auth.uid()) else to_jsonb(now()) end), '{}')
  from pg_attribute a
  where a.attrelid = p_oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''
    and case p_action
          when 'insert' then
               (a.atttypid = 'uuid'::regtype and auth.uid() is not null and a.attname::text like '%\_by' escape '\'
                and (private.record_creator_column(a.attname::text) or (a.attnotnull and not a.atthasdef)))
            or (a.atttypid in ('timestamptz'::regtype, 'timestamp'::regtype) and a.attnotnull and not a.atthasdef
                and a.attname::text like '%\_at' escape '\' and not private.record_settable_time(a.attname::text))
          when 'update' then
               (a.attname::text = 'updated_at' and a.atttypid in ('timestamptz'::regtype, 'timestamp'::regtype))
            or (a.attname::text = 'updated_by' and a.atttypid = 'uuid'::regtype and auth.uid() is not null)
          else false
        end;
$$;

revoke all on function private.record_auto_values(oid, text) from public, anon, authenticated;

-- The return type gains is_system, so the function is replaced.
drop function if exists public.admin_record_columns(text);

create function public.admin_record_columns(p_table text)
returns table (
  column_name text,
  data_type text,
  is_nullable boolean,
  has_default boolean,
  is_primary_key boolean,
  is_generated boolean,
  references_table text,
  enum_values text[],
  is_system boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_oid oid := private.require_records(p_table);
  v_pk text[] := private.record_pk_columns(v_oid);
begin
  return query
    select a.attname::text,
           format_type(a.atttypid, a.atttypmod),
           not a.attnotnull,
           a.atthasdef or a.attidentity <> '',
           a.attname::text = any (v_pk),
           a.attgenerated <> '',
           (select cf.confrelid::regclass::text
              from pg_constraint cf
             where cf.conrelid = v_oid and cf.contype = 'f' and cf.conkey = array[a.attnum]
             limit 1),
           coalesce(
             (select array_agg(e.enumlabel::text order by e.enumsortorder)
                from pg_enum e where e.enumtypid = a.atttypid),
             (select array_agg(m[1] order by ord)
                from pg_constraint ck
                cross join lateral regexp_matches(pg_get_constraintdef(ck.oid), '''((?:[^'']|'''')*)''::', 'g')
                  with ordinality as r(m, ord)
               where ck.conrelid = v_oid and ck.contype = 'c' and ck.conkey = array[a.attnum]
                 and pg_get_constraintdef(ck.oid) ~ ('\(+' || a.attname || ' = ANY \(+ARRAY\[')
                 and ck.oid = (select min(c2.oid) from pg_constraint c2
                                where c2.conrelid = v_oid and c2.contype = 'c' and c2.conkey = array[a.attnum]
                                  and pg_get_constraintdef(c2.oid) ~ ('\(+' || a.attname || ' = ANY \(+ARRAY\[')))
           ),
           private.record_column_is_system(v_oid, a.attnum)
             and not (a.attname::text = any (v_pk) and not a.atthasdef and a.attidentity = '')
    from pg_attribute a
    where a.attrelid = v_oid and a.attnum > 0 and not a.attisdropped
    order by a.attnum;
end;
$$;

revoke all on function public.admin_record_columns(text) from public, anon;
grant execute on function public.admin_record_columns(text) to authenticated;

create or replace function public.admin_record_insert(p_table text, p_values jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_oid oid := private.require_records(p_table);
  v_block text := private.record_write_block(p_table);
  v_auto jsonb;
  v_cols text[];
  v_row jsonb;
begin
  if v_block is not null then
    raise exception '%', v_block using errcode = '42501';
  end if;
  if jsonb_typeof(p_values) is distinct from 'object' then
    raise exception 'values must be a JSON object' using errcode = '22023';
  end if;
  v_cols := private.record_writable_columns(v_oid, array(select jsonb_object_keys(p_values)));
  if cardinality(v_cols) = 0 then
    raise exception 'no known columns in the values' using errcode = '22023';
  end if;
  v_auto := private.record_auto_values(v_oid, 'insert');
  v_cols := v_cols || array(select k from jsonb_object_keys(v_auto) k where k <> all (v_cols));

  execute format(
    'insert into public.%1$I as t (%2$s) select %3$s from jsonb_populate_record(null::public.%1$I, $1) r returning to_jsonb(t)',
    p_table,
    (select string_agg(format('%I', c), ', ') from unnest(v_cols) c),
    (select string_agg(format('r.%I', c), ', ') from unnest(v_cols) c)
  ) into v_row using p_values || v_auto;

  perform private.record_audit(p_table, 'insert', null, v_row);
  return v_row;
end;
$$;

create or replace function public.admin_record_update(p_table text, p_key jsonb, p_values jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_oid oid := private.require_records(p_table);
  v_block text := private.record_write_block(p_table);
  v_pk text[] := private.record_pk_columns(v_oid);
  v_auto jsonb;
  v_cols text[];
  v_old jsonb;
  v_row jsonb;
begin
  if v_block is not null then
    raise exception '%', v_block using errcode = '42501';
  end if;
  if jsonb_typeof(p_values) is distinct from 'object' then
    raise exception 'values must be a JSON object' using errcode = '22023';
  end if;
  -- Keys identify the row; they are not edited.
  v_cols := array(select c from unnest(
    private.record_writable_columns(v_oid, array(select jsonb_object_keys(p_values)))) c
    where c <> all (v_pk));
  if cardinality(v_cols) = 0 then
    raise exception 'nothing to update' using errcode = '22023';
  end if;
  v_auto := private.record_auto_values(v_oid, 'update');
  v_cols := v_cols || array(select k from jsonb_object_keys(v_auto) k where k <> all (v_cols));

  v_old := public.admin_record_get(p_table, p_key);

  execute format(
    'update public.%1$I t set (%2$s) = (select %3$s from jsonb_populate_record(null::public.%1$I, $2) v) from jsonb_populate_record(null::public.%1$I, $1) r where %4$s returning to_jsonb(t)',
    p_table,
    (select string_agg(format('%I', c), ', ') from unnest(v_cols) c),
    (select string_agg(format('v.%I', c), ', ') from unnest(v_cols) c),
    private.record_pk_predicate(v_oid)
  ) into v_row using p_key, p_values || v_auto;

  perform private.record_audit(p_table, 'update', v_old, v_row);
  return v_row;
end;
$$;
