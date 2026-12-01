import { beforeEach, expect, it, vi } from 'vitest';

const { rpc, requireArea } = vi.hoisted(() => ({ rpc: vi.fn(), requireArea: vi.fn() }));
vi.mock('@/lib/supabase/server', () => ({ createClient: async () => ({ rpc }) }));
vi.mock('@/lib/guard', () => ({ requireArea }));
vi.mock('@/lib/configuration/guard', () => ({ hasPermission: vi.fn(async () => true) }));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn(), revalidateTag: vi.fn() }));
vi.mock('next/navigation', () => ({
  redirect: (url: string) => {
    throw new Error(`REDIRECT ${url}`);
  },
}));

const { approveVerificationAction } = await import('@/app/actions/admin');

const REQUEST = '11111111-1111-4111-8111-111111111111';
const VEHICLE = '22222222-2222-4222-8222-222222222222';
const form = (values: Record<string, string>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};

beforeEach(() => {
  vi.resetAllMocks();
  rpc.mockResolvedValue({ data: null, error: null });
});

it('approves a vehicle from its check page and returns there', async () => {
  await expect(
    approveVerificationAction(
      form({ request_id: REQUEST, return_to: `/verifications/vehicles/${VEHICLE}` }),
    ),
  ).rejects.toThrow(`REDIRECT /verifications/vehicles/${VEHICLE}`);
  expect(requireArea).toHaveBeenCalledWith('verifications');
  expect(rpc).toHaveBeenCalledWith('admin_approve_verification', {
    p_request_id: REQUEST,
    p_notes: null,
  });
});

it('shows why the database refused, on the same page', async () => {
  rpc.mockResolvedValue({
    data: null,
    error: {
      message: 'Cannot approve yet. Missing or expired required documents: Vehicle inspection',
    },
  });
  await expect(
    approveVerificationAction(
      form({ request_id: REQUEST, return_to: `/verifications/vehicles/${VEHICLE}` }),
    ),
  ).rejects.toThrow(/REDIRECT \/verifications\/vehicles\/.+\?error=Cannot%20approve%20yet/);
});

it('never returns to a page outside the console', async () => {
  await expect(
    approveVerificationAction(
      form({ request_id: REQUEST, return_to: 'https://evil.example/verifications/vehicles/x' }),
    ),
  ).rejects.toThrow(/REDIRECT \/verifications(\?|$)/);
});
