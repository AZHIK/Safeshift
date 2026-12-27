import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient, userClient } from '../_shared/db.ts';
import { ForbiddenError, InternalError, ValidationError } from '../_shared/errors.ts';
import { getCachedDistance, storeDistance } from '../_shared/maps_cache.ts';
import { googleMapsClient } from '../_shared/provider_factory.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, quoteSchema } from '../_shared/validation.ts';
import type { DistanceResult, RequestContext } from '../_shared/types/index.ts';

export interface QuoteCalculateDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  userClient?: (jwt: string) => SupabaseClient;
  mapsDistance?: (
    origin: { lat: number; lng: number },
    destination: { lat: number; lng: number },
  ) => Promise<DistanceResult>;
}

function geography(point: { lat: number; lng: number }): string {
  return `SRID=4326;POINT(${point.lng} ${point.lat})`;
}

type Point = { lat: number; lng: number };

/** Looks up a typed promo code. Validity is decided by the quote RPC. */
async function resolvePromoCode(service: SupabaseClient, code: string): Promise<string> {
  const { data, error } = await service
    .from('promo_codes')
    .select('id')
    .eq('code', code)
    .maybeSingle();
  if (error) throw error;
  if (!data?.id) throw new ValidationError(`Promo code ${code} does not exist`);
  return data.id as string;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: QuoteCalculateDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  if (auth.role !== 'customer' && auth.role !== 'business') {
    throw new ForbiddenError('Only customer or business profiles may create quotes');
  }

  const body = await parseJsonBody(req, quoteSchema);
  const client = deps.userClient ? deps.userClient(auth.token) : userClient(auth.token);
  const service = deps.service ?? serviceClient();

  const legDistance = (origin: Point, destination: Point): Promise<DistanceResult> =>
    deps.mapsDistance
      ? deps.mapsDistance(origin, destination)
      : (async () => {
          const cached = await getCachedDistance(service, origin, destination, 'driving');
          if (cached) return cached;
          const maps = await googleMapsClient(ctx.requestId);
          const result = await maps.calculateDistance([origin], [destination], 'driving');
          try {
            await storeDistance(service, origin, destination, 'driving', result);
          } catch {
            // Cache is an optimization; quote creation must still succeed.
          }
          return result;
        })();

  // The priced route visits every extra stop in order: one leg per hop.
  const stops = body.stops ?? [];
  const route: Point[] = [body.pickup, ...stops, body.destination];
  const legs = await Promise.all(
    route.slice(1).map((point, index) => legDistance(route[index], point)),
  );
  const distance: DistanceResult = {
    distance_km: Math.round(legs.reduce((sum, leg) => sum + leg.distance_km, 0) * 100) / 100,
    duration_min: Math.round(legs.reduce((sum, leg) => sum + leg.duration_min, 0) * 100) / 100,
  };

  const promoCodeId = body.promo_code
    ? await resolvePromoCode(service, body.promo_code)
    : (body.promo_code_id ?? null);

  const { data: quoteId, error } = await service.rpc('quote_calculate_and_persist', {
    p_customer_id: auth.userId,
    p_pickup_location: geography(body.pickup),
    p_pickup_address: body.pickup.address,
    p_destination_location: geography(body.destination),
    p_destination_address: body.destination.address,
    p_vehicle_type_id: body.vehicle_type_id,
    p_cargo_type_id: body.cargo_type_id ?? null,
    // Price never depends on weight or volume (0220); none is sent.
    p_cargo_weight_kg: null,
    p_cargo_volume_m3: null,
    p_cargo_description: body.cargo_description ?? null,
    p_declared_value_tzs: body.declared_value_tzs ?? null,
    p_scheduled_at: body.scheduled_at ?? null,
    p_stop_count: stops.length > 0 ? stops.length + 2 : (body.stop_count ?? 2),
    p_waiting_minutes: body.waiting_minutes ?? 0,
    p_equipment_ids: body.equipment_ids ?? [],
    p_promo_code_id: promoCodeId,
    p_distance_km: distance.distance_km,
    p_duration_min: distance.duration_min,
    p_loading_help: body.loading_help ?? false,
    p_unloading_help: body.unloading_help ?? false,
    p_waypoints: stops.map((stop) => ({ lat: stop.lat, lng: stop.lng, address: stop.address })),
  });

  if (error) throw error;
  if (!quoteId) throw new InternalError('Quote RPC returned no identifier');

  // The route is priced the same for every service; the service and its
  // details are attached (and checked against the service catalogue) after.
  if (body.service_type !== 'general') {
    const { error: serviceError } = await service.rpc('quote_set_service', {
      p_quote_id: quoteId,
      p_service_type: body.service_type,
      p_service_details: body.service_details,
    });
    if (serviceError) {
      if (serviceError.code === '22023') throw new ValidationError(serviceError.message);
      throw serviceError;
    }
  }

  const { data: quote, error: quoteError } = await client
    .from('quotes')
    .select('pricing_breakdown_snapshot, expires_at')
    .eq('id', quoteId)
    .single();

  if (quoteError) throw quoteError;
  if (!quote) throw new InternalError('Unable to read persisted quote');

  return success(
    {
      quote_id: quoteId,
      service_type: body.service_type,
      breakdown: quote.pricing_breakdown_snapshot,
      expires_at: quote.expires_at,
    },
    201,
  );
}
