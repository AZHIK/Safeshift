import { csvRow } from '@/lib/csv';
import { periodRange } from '@/lib/fleet';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** The fleet's statement for a period: one line per completed job. */
export async function GET(request: Request) {
  await requireArea('fleets');
  const url = new URL(request.url);
  const supabase = await createClient();
  let fleetId = url.searchParams.get('fleet');
  if (!fleetId || !UUID.test(fleetId)) {
    const { data } = await supabase.rpc('fleet_my_fleets');
    fleetId = ((data ?? []) as { id: string }[])[0]?.id ?? null;
  }
  if (!fleetId) return new Response('No fleet.', { status: 404 });
  const period = periodRange(
    url.searchParams.get('from') ?? undefined,
    url.searchParams.get('to') ?? undefined,
  );
  const { data, error } = await supabase.rpc('fleet_statement', {
    p_fleet: fleetId,
    p_from: period.from,
    p_to: period.to,
  });
  if (error)
    return new Response('The statement could not be made. Check your access and the dates.', {
      status: 400,
    });
  const lines = (data ?? []) as {
    accrued_at: string;
    job_id: string;
    driver_name: string | null;
    gross: number;
    commission: number;
    withholding: number;
    net: number;
    currency_code: string;
    payout_status: string;
    refunded: boolean;
  }[];
  const body =
    csvRow([
      'Date',
      'Job',
      'Driver',
      'Fare',
      'SafeShift commission',
      'Withholding tax',
      'Earned',
      'Currency',
      'Payout',
      'Refunded',
    ]) +
    lines
      .map((l) =>
        csvRow([
          l.accrued_at.slice(0, 10),
          l.job_id,
          l.driver_name ?? '',
          l.gross,
          l.commission,
          l.withholding,
          l.net,
          l.currency_code,
          l.payout_status.replaceAll('_', ' '),
          l.refunded ? 'yes' : 'no',
        ]),
      )
      .join('');
  const [from, to] = period.label.split(' to ');
  return new Response(body, {
    headers: {
      'Content-Type': 'text/csv; charset=utf-8',
      'Content-Disposition': `attachment; filename="fleet-statement-${from}-to-${to}.csv"`,
      'Cache-Control': 'private, no-store',
    },
  });
}
