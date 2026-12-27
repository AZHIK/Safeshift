-- 0221_simpler_service_details.sql
--
-- The customer app now collects service details inline on the booking sheet,
-- asking only what is needed in practice:
--   * Tuma mkoani: bus company, destination town, receiver phone. The
--     receiver's name and who pays the bus fare are settled at the bus
--     office, so they are no longer required.
--   * Pokea mkoani: bus company and the receipt (waybill) number. The parcel
--     is released on the receipt number; the consignee name is optional.
-- Moves can be booked for later the same day: two hours ahead instead of 12.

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
    when 'tuma_mkoani' then array['bus_operator', 'destination_town', 'receiver_phone']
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
   set min_lead_minutes = 120
 where service_type = 'kuhama';
