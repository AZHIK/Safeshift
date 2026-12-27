-- 0223_tuma_receiving_station.sql
--
-- Tuma mkoani and Pokea mkoani are switched off for now. They come back in a
-- later phase, connected to the bus companies' systems. Their catalogue rows,
-- enum values and detail rules stay, so turning them back on is a catalogue
-- change. For that phase, Tuma mkoani also requires the station where the
-- parcel is collected upcountry (kituo cha kupokelea mzigo).

create or replace function private.service_details_error(
  p_service public.service_type,
  p_details jsonb
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_missing text;
  v_required text[];
begin
  if p_details is null or jsonb_typeof(p_details) <> 'object' then
    return 'service details must be an object';
  end if;

  v_required := case p_service
    when 'kuhama' then array['move_kind', 'move_size']
    when 'tuma_mkoani' then array['bus_operator', 'destination_town', 'receiving_station', 'receiver_phone']
    when 'pokea_mkoani' then array['bus_operator', 'waybill_number']
    when 'delivery' then array['recipient_name', 'recipient_phone']
    else array[]::text[]
  end;

  select k into v_missing
    from unnest(v_required) k
   where coalesce(btrim(p_details ->> k), '') = ''
   limit 1;
  if v_missing is not null then
    return format('%s needs %s', p_service, v_missing);
  end if;

  if p_service = 'kuhama' and p_details ->> 'move_kind' not in ('house', 'office') then
    return 'move_kind must be house or office';
  end if;
  if p_service = 'tuma_mkoani' and p_details ? 'freight_payer'
     and p_details ->> 'freight_payer' not in ('customer', 'receiver') then
    return 'freight_payer must be customer or receiver';
  end if;
  if p_service = 'delivery' and p_details ? 'cod_amount_tzs'
     and (jsonb_typeof(p_details -> 'cod_amount_tzs') <> 'number'
          or (p_details ->> 'cod_amount_tzs')::numeric < 0) then
    return 'cod_amount_tzs must be a non-negative number';
  end if;

  return null;
end;
$$;

revoke all on function private.service_details_error(public.service_type, jsonb) from public, anon, authenticated;

update public.service_catalog
   set is_active = false
 where service_type in ('tuma_mkoani', 'pokea_mkoani');
