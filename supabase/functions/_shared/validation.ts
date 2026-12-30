import { z } from 'npm:zod@3.23.8';
import { ValidationError } from './errors.ts';

export const coordinateSchema = z.object({
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
});

const optionalUuid = z.string().uuid().optional();
const optionalText = z.string().trim().min(1).max(2_000).optional();

const shortText = z.string().trim().min(1).max(120);
const phone = z
  .string()
  .trim()
  .regex(/^\+?[0-9 ]{7,20}$/, 'phone number format is invalid');

/** One floor/lift/parking description per move address. */
const moveAccessSchema = z
  .object({
    floor: z.number().int().min(0).max(60),
    has_lift: z.boolean(),
    walk_metres: z.number().int().min(0).max(1_000).optional(),
  })
  .strict();

/** Per-service booking details, keyed by service_type (0219_service_types.sql). */
export const serviceDetailSchemas = {
  general: z.object({}).strict(),
  kuhama: z
    .object({
      move_kind: z.enum(['house', 'office']),
      move_size: z.enum([
        'room',
        'one_bedroom',
        'two_bedroom',
        'three_plus',
        'small_office',
        'large_office',
      ]),
      helpers: z.number().int().min(0).max(12).optional(),
      pickup_access: moveAccessSchema.optional(),
      dropoff_access: moveAccessSchema.optional(),
      needs_packing: z.boolean().optional(),
      needs_assembly: z.boolean().optional(),
    })
    .strict(),
  after_shopping: z
    .object({
      ride_along: z.boolean().optional(),
      market_name: shortText.optional(),
      shop_contact_phone: phone.optional(),
    })
    .strict(),
  tuma_mkoani: z
    .object({
      bus_operator: shortText,
      destination_town: shortText,
      /** Kituo cha kupokelea mzigo: where the receiver collects it upcountry. */
      receiving_station: shortText,
      receiver_name: shortText.optional(),
      receiver_phone: phone,
      freight_payer: z.enum(['customer', 'receiver']).optional(),
      bus_departure_at: z.string().datetime().optional(),
    })
    .strict(),
  pokea_mkoani: z
    .object({
      bus_operator: shortText,
      waybill_number: z.string().trim().min(1).max(60),
      consignee_name: shortText.optional(),
      origin_town: shortText.optional(),
      expected_arrival_at: z.string().datetime().optional(),
      office_fees_tzs: z.number().nonnegative().max(10_000_000).optional(),
    })
    .strict(),
  delivery: z
    .object({
      recipient_name: shortText,
      recipient_phone: phone,
      order_reference: z.string().trim().min(1).max(60).optional(),
      cod_amount_tzs: z.number().nonnegative().max(50_000_000).optional(),
    })
    .strict(),
} as const;

export type ServiceType = keyof typeof serviceDetailSchemas;
export const serviceTypes = Object.keys(serviceDetailSchemas) as [ServiceType, ...ServiceType[]];

export const quoteSchema = z
  .object({
    pickup: coordinateSchema.extend({ address: z.string().trim().min(1).max(500) }),
    destination: coordinateSchema.extend({ address: z.string().trim().min(1).max(500) }),
    vehicle_type_id: z.string().uuid(),
    cargo_type_id: optionalUuid,
    cargo_description: z.string().trim().max(1_000).optional(),
    declared_value_tzs: z.number().nonnegative().optional(),
    scheduled_at: z.string().datetime().optional(),
    stop_count: z.number().int().min(2).max(20).optional(),
    waiting_minutes: z.number().int().min(0).max(1_440).optional(),
    equipment_ids: z.array(z.string().uuid()).max(20).optional(),
    promo_code_id: optionalUuid,
    /** Promo code as the customer typed it; resolved to promo_code_id server-side. */
    promo_code: z
      .string()
      .trim()
      .transform((value) => value.toUpperCase())
      .pipe(z.string().regex(/^[A-Z0-9][A-Z0-9_-]{2,31}$/, 'promo code format is invalid'))
      .optional(),
    /** Extra stops between pickup and destination, in route order. */
    stops: z
      .array(coordinateSchema.extend({ address: z.string().trim().min(1).max(500) }))
      .max(8)
      .optional(),
    loading_help: z.boolean().optional(),
    unloading_help: z.boolean().optional(),
    /** The SafeShift service being booked; general when left out. */
    service_type: z.enum(serviceTypes).default('general'),
    /** Details for service_type, checked against serviceDetailSchemas. */
    service_details: z.record(z.unknown()).default({}),
  })
  .transform((value, ctx) => {
    const parsed = serviceDetailSchemas[value.service_type].safeParse(value.service_details);
    if (!parsed.success) {
      for (const issue of parsed.error.issues) {
        ctx.addIssue({ ...issue, path: ['service_details', ...issue.path] });
      }
      return z.NEVER;
    }
    if (value.service_type === 'kuhama' && !value.scheduled_at) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['scheduled_at'],
        message: 'a move must be booked for a date and time',
      });
      return z.NEVER;
    }
    return { ...value, service_details: parsed.data as Record<string, unknown> };
  });

export const paymentInitiateSchema = z
  .object({
    job_id: z.string().uuid(),
    amount: z.number().positive().optional(),
    phone: z.string().trim().min(7).max(32).optional(),
    card_token: z.string().trim().min(1).max(500).optional(),
    payment_method_id: optionalUuid,
  })
  .refine(
    (value) =>
      value.phone !== undefined ||
      value.card_token !== undefined ||
      value.payment_method_id !== undefined,
    {
      message: 'phone, card_token, or payment_method_id is required',
      path: ['phone'],
    },
  );

const gatewayCode = z.enum(['selcom', 'flutterwave', 'clickpesa', 'snippe']);
const mobileMoneyPhone = z
  .string()
  .trim()
  .regex(/^\+?[0-9]{9,15}$/, 'phone must be a mobile money number such as 255712345678');

/**
 * payment-initiate: pay a job through the country default gateway.
 *
 * The app deliberately cannot nominate a provider. Provider routing and
 * failover are operational decisions, not a customer-facing choice.
 */
export const gatewayPaymentInitiateSchema = z.object({
  job_id: z.string().uuid(),
  phone: mobileMoneyPhone,
  payment_method_id: optionalUuid,
});

export const paymentStatusSchema = z.object({
  job_id: z.string().uuid(),
});

/** wallet-topup-initiate: a driver or fleet owner loads their wallet. */
export const walletTopupSchema = z.object({
  amount: z.number().int().min(1_000).max(5_000_000),
  phone: mobileMoneyPhone,
  provider_code: gatewayCode.optional(),
  fleet_id: optionalUuid,
});

export const walletTopupStatusSchema = z.object({
  topup_id: z.string().uuid(),
});

/** Snippe pays out 5,000 TZS or more. */
export const walletWithdrawSchema = z.object({
  amount: z.number().int().min(5_000).max(5_000_000),
  phone: mobileMoneyPhone,
  provider_code: gatewayCode.optional(),
  fleet_id: optionalUuid,
});

export const walletWithdrawStatusSchema = z.object({
  withdrawal_id: z.string().uuid(),
});

export const refundSchema = z.object({
  payment_id: z.string().uuid(),
  amount: z.number().positive(),
  reason: z.string().trim().min(3).max(1_000),
  refund_type: z.enum(['full', 'partial']).default('partial'),
});

/** A new staff account for the admin console (admin-staff-create). */
export const staffCreateSchema = z.object({
  email: z.string().trim().toLowerCase().email().max(254),
  full_name: z.string().trim().min(2).max(120),
  phone: z
    .string()
    .trim()
    .regex(/^\+[1-9][0-9]{7,14}$/, 'Use the international format, for example +255712345678')
    .optional()
    .or(z.literal('').transform(() => undefined)),
  role_name: z
    .string()
    .trim()
    .regex(/^[a-z][a-z0-9_]{1,63}$/),
  country_id: optionalUuid,
  city_id: optionalUuid,
  expires_at: z
    .string()
    .datetime({ offset: true })
    .optional()
    .or(z.literal('').transform(() => undefined)),
});

export const fleetCreateSchema = z.object({
  /** Chosen by the console when the form opens, so a repeated submit makes one fleet. */
  fleet_id: z.string().uuid(),
  fleet_name: z.string().trim().min(1).max(160),
  city_id: z.string().uuid(),
  owner_email: z.string().trim().toLowerCase().email().max(254),
  owner_full_name: z.string().trim().min(2).max(120),
  owner_phone: z
    .string()
    .trim()
    .regex(/^\+[1-9][0-9]{7,14}$/, 'Use the international format, for example +255712345678')
    .optional()
    .or(z.literal('').transform(() => undefined)),
});

export const fleetDriverCreateSchema = z.object({
  fleet_id: z.string().uuid(),
  full_name: z.string().trim().min(2).max(120),
  phone: z
    .string()
    .trim()
    .regex(/^\+[1-9][0-9]{7,14}$/, 'Use the international format, for example +255712345678'),
  email: z
    .string()
    .trim()
    .toLowerCase()
    .email()
    .max(254)
    .optional()
    .or(z.literal('').transform(() => undefined)),
  home_city_id: z.string().uuid("Choose the driver's home city"),
  // Required, as in the driver app's own sign-up (one standard, migration 0192).
  licence_number: z.string().trim().min(2, 'Enter the driving licence number').max(64),
  licence_expiry: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Enter the licence expiry date'),
});

export const smsSchema = z.object({
  to: z.string().trim().min(7).max(32).optional(),
  profile_id: optionalUuid,
  body: optionalText,
  template_code: optionalText,
  variables: z.record(z.string(), z.union([z.string(), z.number(), z.boolean()])).optional(),
  reference_type: optionalText,
  reference_id: optionalUuid,
});

export const emailSchema = z.object({
  to: z.string().email().optional(),
  profile_id: optionalUuid,
  subject: z.string().trim().min(1).max(300).optional(),
  html: z.string().min(1).max(200_000).optional(),
  text: z.string().min(1).max(200_000).optional(),
  template_code: optionalText,
  variables: z.record(z.string(), z.union([z.string(), z.number(), z.boolean()])).optional(),
  reference_type: optionalText,
  reference_id: optionalUuid,
});

export const pushSchema = z
  .object({
    profile_id: optionalUuid,
    device_token: z.string().trim().min(1).max(4_096).optional(),
    title: z.string().trim().min(1).max(200),
    body: z.string().trim().min(1).max(2_000),
    data: z.record(z.string(), z.string()).optional(),
    deep_link: z.string().trim().max(1_000).optional(),
  })
  .refine((value) => value.profile_id !== undefined || value.device_token !== undefined, {
    message: 'profile_id or device_token is required',
    path: ['profile_id'],
  });

export const notificationDispatchSchema = z.object({
  profile_id: z.string().uuid(),
  template_code: z.string().trim().min(1).max(120),
  channels: z
    .array(z.enum(['push', 'sms', 'email']))
    .min(1)
    .max(3),
  variables: z.record(z.string(), z.union([z.string(), z.number(), z.boolean()])).default({}),
  reference_type: optionalText,
  reference_id: optionalUuid,
});

/** Broadcast one live promotion to eligible customer accounts. */
export const promoCampaignSchema = z.object({
  promo_id: z.string().uuid(),
  channels: z
    .array(z.enum(['push', 'sms']))
    .min(1)
    .max(2)
    .default(['push']),
});

export const mapsDistanceSchema = z.object({
  origins: z.array(coordinateSchema).min(1).max(25),
  destinations: z.array(coordinateSchema).min(1).max(25),
  mode: z.enum(['driving', 'walking', 'bicycling', 'transit']).default('driving'),
});

export const mapsRouteSchema = z.object({
  origin: coordinateSchema,
  destination: coordinateSchema,
  /** Intermediate stops, visited in order. */
  waypoints: z.array(coordinateSchema).max(8).optional(),
  mode: z.enum(['driving']).default('driving'),
});

export const mapsGeocodeSchema = z.union([
  z.object({ address: z.string().trim().min(1).max(500) }),
  z.object({ lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180) }),
]);

export const payoutSchema = z.object({
  payout_id: z.string().uuid(),
  provider_code: gatewayCode.optional(),
});

export const dataExportSchema = z
  .object({
    request_id: optionalUuid,
    profile_id: optionalUuid,
  })
  .refine((value) => value.request_id !== undefined || value.profile_id !== undefined, {
    message: 'request_id or profile_id is required',
    path: ['request_id'],
  });

export const sosAlertSchema = z.object({
  alert_id: z.string().uuid(),
  job_id: z.string().uuid().optional(),
  note: z.string().trim().max(1_000).optional(),
});

export const tripShareSchema = z.object({
  job_id: z.string().uuid(),
});

export const authValidateQuerySchema = z.object({});

export async function parseJsonBody<T>(req: Request, schema: z.ZodType<T>): Promise<T> {
  let raw: unknown;
  try {
    raw = await req.json();
  } catch {
    throw new ValidationError('Request body must be valid JSON');
  }

  const result = schema.safeParse(raw);
  if (!result.success) {
    throw new ValidationError(
      'Request validation failed',
      result.error.issues.map((issue) => ({
        field: issue.path.join('.') || null,
        message: issue.message,
        code: issue.code,
      })),
    );
  }

  return result.data;
}

export { z };
