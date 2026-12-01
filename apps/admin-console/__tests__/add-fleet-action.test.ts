import { beforeEach, expect, it, vi } from 'vitest';

const { invoke, requireArea } = vi.hoisted(() => ({ invoke: vi.fn(), requireArea: vi.fn() }));
vi.mock('@/lib/supabase/server', () => ({ createClient: async () => ({ functions: { invoke } }) }));
vi.mock('@/lib/guard', () => ({ requireArea }));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn() }));
vi.mock('@/lib/money/money', () => ({ edgeErrorMessage: async (e: Error) => e.message }));

const { addFleetAction, newFleetForm } = await import('@/app/(console)/fleets/add-fleet');

const form = (values: Record<string, string>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};
const filled = {
  fleet_name: 'Mwanza Movers',
  city_id: '22222222-2222-4222-8222-222222222222',
  owner_full_name: 'Neema Owner',
  owner_email: 'Owner@Fleet.example',
  owner_phone: '+255 712 345 678',
};

beforeEach(() => vi.resetAllMocks());

it('registers the fleet with a new owner account and shows the password once', async () => {
  invoke.mockResolvedValue({
    data: {
      data: {
        fleet_name: 'Mwanza Movers',
        registration_number: 'FLT-2026-00042',
        owner_full_name: 'Neema Owner',
        owner_email: 'owner@fleet.example',
        temporary_password: 'Temp-1',
      },
    },
    error: null,
  });
  const initial = await newFleetForm();
  const state = await addFleetAction(initial, form(filled));
  expect(requireArea).toHaveBeenCalledWith('fleets');
  expect(invoke).toHaveBeenCalledWith('admin-fleet-create', {
    body: {
      fleet_id: initial.fleetId,
      fleet_name: 'Mwanza Movers',
      city_id: filled.city_id,
      owner_email: 'owner@fleet.example',
      owner_full_name: 'Neema Owner',
      owner_phone: '+255712345678',
    },
  });
  expect(state).toMatchObject({
    status: 'created',
    temporaryPassword: 'Temp-1',
    fleetId: initial.fleetId,
    registrationNumber: 'FLT-2026-00042',
  });
});

it('keeps the same fleet id when a submit is retried', async () => {
  invoke.mockResolvedValue({ data: null, error: new Error('The fleet could not be created') });
  const initial = await newFleetForm();
  const failed = await addFleetAction(initial, form(filled));
  await addFleetAction(failed, form(filled));
  expect(invoke.mock.calls[0][1].body.fleet_id).toBe(initial.fleetId);
  expect(invoke.mock.calls[1][1].body.fleet_id).toBe(initial.fleetId);
});

it('points at the email field when the email already has an account', async () => {
  invoke.mockResolvedValue({ data: null, error: new Error('This email already has an account.') });
  const state = await addFleetAction(await newFleetForm(), form(filled));
  expect(state).toMatchObject({ status: 'error', field: 'owner_email' });
});

it('checks the form before calling the server', async () => {
  const state = await addFleetAction(
    await newFleetForm(),
    form({ ...filled, owner_email: 'not-an-email' }),
  );
  expect(state).toMatchObject({ status: 'error', field: 'owner_email' });
  expect(invoke).not.toHaveBeenCalled();
});
