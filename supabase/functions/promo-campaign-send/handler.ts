import { type AuthDeps, defaultAuthDeps, requireAdmin } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ValidationError } from '../_shared/errors.ts';
import {
  deliverPush,
  deliverSms,
  type DeliveryClients,
  loadNotification,
} from '../_shared/notifications.ts';
import { fcmClient, mesejiClient } from '../_shared/provider_factory.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, promoCampaignSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

const BATCH_SIZE = 25;
const MAX_RECIPIENTS = 1_000;

type Promo = {
  id: string;
  code: string;
  name: string;
  description: string | null;
  country_id: string | null;
  is_active: boolean;
  valid_from: string;
  valid_to: string;
};

type Profile = { id: string };

export interface PromoCampaignDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  clients?: DeliveryClients;
}

/**
 * Sends a preference-aware promo notification to customers who are currently
 * eligible under the basic promotion rules. Quote-specific conditions such as
 * service zone, vehicle, cargo and minimum fare are clearly rechecked later.
 *
 * A bounded batch makes this admin-initiated HTTP action predictable. The
 * response tells the console if an operator needs to send a larger campaign
 * through the future queued campaign worker.
 */
export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PromoCampaignDeps = {},
): Promise<Response> {
  await requireAdmin(req, 'send_notification', deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, promoCampaignSchema);
  const service = deps.service ?? serviceClient();

  const { data: promo, error: promoError } = await service
    .from('promo_codes')
    .select('id, code, name, description, country_id, is_active, valid_from, valid_to')
    .eq('id', body.promo_id)
    .maybeSingle();
  if (promoError) throw promoError;
  if (!promo) throw new ValidationError('Promotion was not found');
  const livePromo = promo as Promo;
  const now = new Date();
  if (
    !livePromo.is_active ||
    new Date(livePromo.valid_from).getTime() > now.getTime() ||
    new Date(livePromo.valid_to).getTime() <= now.getTime()
  ) {
    throw new ValidationError('Only an active, currently valid promotion can be announced');
  }

  let candidatesQuery = service
    .from('profiles')
    .select('id', { count: 'exact' })
    .eq('primary_role', 'customer')
    .eq('is_active', true);
  if (livePromo.country_id)
    candidatesQuery = candidatesQuery.eq('default_country_id', livePromo.country_id);
  const {
    data: candidates,
    error: candidatesError,
    count,
  } = await candidatesQuery.order('id').limit(MAX_RECIPIENTS);
  if (candidatesError) throw candidatesError;

  const clients = deps.clients ?? (await buildClients(ctx.requestId));
  const summary = {
    scanned: 0,
    eligible: 0,
    queued: 0,
    sent: 0,
    skipped: 0,
    failed: 0,
    remaining: Math.max(0, (count ?? 0) - (candidates?.length ?? 0)),
  };

  for (const batch of chunks((candidates ?? []) as Profile[], BATCH_SIZE)) {
    await Promise.all(
      batch.map(async (profile) => {
        summary.scanned += 1;
        const { data: valid, error: validError } = await service.rpc('promo_code_valid', {
          p_promo_code_id: livePromo.id,
          p_profile_id: profile.id,
          p_at_time: now.toISOString(),
        });
        if (validError || valid !== true) return;
        summary.eligible += 1;

        for (const channel of [...new Set(body.channels)]) {
          const { data: notificationId, error: notificationError } = await service.rpc(
            'send_notification',
            {
              p_profile_id: profile.id,
              p_template_code: 'promo_campaign',
              p_channel: channel,
              p_variables: {
                promo_code: livePromo.code,
                promo_name: livePromo.name,
                promo_description:
                  livePromo.description?.trim() ||
                  'Open the app to view the offer and check it for your route.',
              },
              p_reference_type: 'promo_code',
              p_reference_id: livePromo.id,
            },
          );
          if (notificationError) {
            summary.failed += 1;
            continue;
          }
          if (!notificationId) {
            // The customer has opted out, is in quiet hours, or has no target
            // for this channel. That is an intentional successful skip.
            summary.skipped += 1;
            continue;
          }

          summary.queued += 1;
          try {
            const row = await loadNotification(service, String(notificationId));
            if (channel === 'push') await deliverPush(service, row, clients);
            else await deliverSms(service, row, clients);
            summary.sent += 1;
          } catch {
            // The delivery helper marks the log row failed with provider data.
            summary.failed += 1;
          }
        }
      }),
    );
  }

  return success({ promo_id: livePromo.id, channels: body.channels, ...summary });
}

function chunks<T>(items: T[], size: number): T[][] {
  const result: T[][] = [];
  for (let index = 0; index < items.length; index += size) {
    result.push(items.slice(index, index + size));
  }
  return result;
}

async function buildClients(requestId: string): Promise<DeliveryClients> {
  const clients: DeliveryClients = {};
  const results = await Promise.allSettled([mesejiClient(requestId), fcmClient(requestId)]);
  if (results[0].status === 'fulfilled') clients.meseji = results[0].value;
  if (results[1].status === 'fulfilled') clients.fcm = results[1].value;
  return clients;
}
