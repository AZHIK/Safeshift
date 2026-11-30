import { beforeEach, describe, expect, it, vi } from 'vitest';

import {
  createMockClient,
  type MockClient,
  type MockHandler,
  type MockRpcHandler,
} from './helpers/mock-supabase';

const ALERT = 'bbbbbbbb-2222-4222-8222-222222222222';
const TICKET = 'cccccccc-3333-4333-8333-333333333333';

vi.mock('next/cache', () => ({ revalidatePath: vi.fn(), revalidateTag: vi.fn() }));

class Redirect extends Error {
  constructor(public readonly url: string) {
    super(url);
  }
}
vi.mock('next/navigation', () => ({
  redirect: vi.fn((url: string) => {
    throw new Redirect(url);
  }),
}));

let currentClient: MockClient;
const requireArea = vi.hoisted(() => vi.fn(async () => ({ userId: 'staff', role: 'operations' })));
vi.mock('@/lib/guard', () => ({ requireArea }));
vi.mock('@/lib/supabase/server', () => ({ createClient: vi.fn(async () => currentClient) }));

let held = new Set<string>();
vi.mock('@/lib/configuration/guard', () => ({
  hasPermission: vi.fn(async (permission: string) => held.has(permission)),
}));

async function run(action: (fd: FormData) => Promise<void>, fields: Record<string, string>) {
  const fd = new FormData();
  for (const [k, v] of Object.entries(fields)) fd.set(k, v);
  try {
    await action(fd);
  } catch (error) {
    if (error instanceof Redirect) return decodeURIComponent(error.url);
    throw error;
  }
  throw new Error('action did not redirect');
}

function client(handler: MockHandler, rpc?: MockRpcHandler) {
  currentClient = createMockClient(handler, rpc);
  return currentClient;
}

describe('marking an alert as seen', () => {
  beforeEach(() => {
    vi.resetModules();
    held = new Set(['manage_incidents']);
  });

  it('returns to Home and says the alert is still active', async () => {
    const c = client(() => ({ data: [{ id: ALERT }], error: null }));
    const { acknowledgeAlertAction } = await import('@/app/actions/admin');
    const url = await run(acknowledgeAlertAction, {
      alert_id: ALERT,
      status: 'acknowledged',
      return_to: '/dashboard',
    });
    expect(url).toBe(`/dashboard?ok=Seen by you. This alert is still active.#alert-${ALERT}`);
    const update = c.requests.find((r) => r.operation === 'update');
    // Only a new alert can be marked as seen.
    expect(update?.filters).toContainEqual({ column: 'status', operator: 'eq', value: 'open' });
    expect(update?.payload?.status).toBe('acknowledged');
  });

  it('tells the person who saw it first when a colleague got there before them', async () => {
    client(
      (request) =>
        request.operation === 'update'
          ? { data: [], error: null }
          : {
              data: {
                status: 'acknowledged',
                acknowledged_by: 'colleague-id',
                acknowledged_at: '2026-11-25T11:00:00Z',
              },
              error: null,
            },
      (name) =>
        name === 'admin_profile_summaries'
          ? { data: [{ profile_id: 'colleague-id', full_name: 'Amina Juma' }], error: null }
          : { data: null, error: null },
    );
    const { acknowledgeAlertAction } = await import('@/app/actions/admin');
    const url = await run(acknowledgeAlertAction, {
      alert_id: ALERT,
      status: 'acknowledged',
      return_to: '/incidents?status=open',
    });
    expect(url).toBe(
      `/incidents?status=open&ok=Already seen by Amina Juma at 25 Nov at 14:00 (East Africa Time). This alert is still active.#alert-${ALERT}`,
    );
  });

  it('refuses staff who can read alerts but not change them, without writing', async () => {
    held = new Set(['view_incidents']);
    const c = client(() => ({ data: [], error: null }));
    const { acknowledgeAlertAction } = await import('@/app/actions/admin');
    const url = await run(acknowledgeAlertAction, {
      alert_id: ALERT,
      status: 'acknowledged',
      return_to: '/dashboard',
    });
    expect(url).toContain('/dashboard?error=Your role can read safety alerts but not change them.');
    expect(c.requests.some((r) => r.operation === 'update')).toBe(false);
  });

  it('ignores a return path outside the safety pages', async () => {
    client(() => ({ data: [{ id: ALERT }], error: null }));
    const { acknowledgeAlertAction } = await import('@/app/actions/admin');
    const url = await run(acknowledgeAlertAction, {
      alert_id: ALERT,
      status: 'resolved',
      return_to: '//evil.example',
    });
    expect(url).toBe(`/incidents?ok=Alert resolved.#alert-${ALERT}`);
  });
});

describe('ticket messages', () => {
  beforeEach(() => vi.resetModules());

  it('saves a staff note as internal and says only staff can read it', async () => {
    const c = client(() => ({ data: null, error: null }));
    const { replyTicketAction } = await import('@/app/actions/admin');
    const url = await run(replyTicketAction, {
      ticket_id: TICKET,
      audience: 'staff',
      message: 'Called the driver.',
    });
    expect(url).toBe(`/support/${TICKET}?ok=Note saved. Only staff can read it.&sent=1#reply`);
    expect(c.requests.find((r) => r.operation === 'insert')?.payload?.is_internal_note).toBe(true);
  });

  it('sends a customer reply as a customer-visible message', async () => {
    const c = client(() => ({ data: null, error: null }));
    const { replyTicketAction } = await import('@/app/actions/admin');
    const url = await run(replyTicketAction, {
      ticket_id: TICKET,
      audience: 'customer',
      message: 'Your refund is on its way.',
    });
    expect(url).toContain('ok=Reply sent to the customer.');
    expect(c.requests.find((r) => r.operation === 'insert')?.payload?.is_internal_note).toBe(false);
  });

  it('never guesses the audience', async () => {
    const c = client(() => ({ data: null, error: null }));
    const { replyTicketAction } = await import('@/app/actions/admin');
    const url = await run(replyTicketAction, { ticket_id: TICKET, message: 'Hello' });
    expect(url).toContain('error=Choose who can read this message');
    expect(c.requests.some((r) => r.operation === 'insert')).toBe(false);
  });

  it('keeps the draft and says so when sending fails', async () => {
    client(() => ({ data: null, error: { message: 'network down' } }));
    const { replyTicketAction } = await import('@/app/actions/admin');
    const url = await run(replyTicketAction, {
      ticket_id: TICKET,
      audience: 'customer',
      message: 'Hello',
    });
    expect(url).toContain(
      'error=The reply was not sent: network down. Your message is still in the box.',
    );
    expect(url).not.toContain('sent=1');
  });
});
