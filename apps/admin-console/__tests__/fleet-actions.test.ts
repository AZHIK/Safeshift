import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpc, invoke, requireArea } = vi.hoisted(() => ({
  rpc: vi.fn(),
  invoke: vi.fn(),
  requireArea: vi.fn(),
}));
vi.mock('@/lib/supabase/server', () => ({
  createClient: async () => ({ rpc, functions: { invoke } }),
}));
vi.mock('@/lib/guard', () => ({ requireArea }));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn() }));
vi.mock('next/navigation', () => ({
  redirect: (url: string) => {
    throw new Error(`REDIRECT ${url}`);
  },
}));
vi.mock('@/lib/money/money', () => ({ edgeErrorMessage: async (e: Error) => e.message }));

const actions = await import('@/app/(console)/fleet/actions');
const { periodRange, fleetHref } = await import('@/lib/fleet');

const FLEET = '33333333-3333-4333-8333-333333333333';
const ID = '44444444-4444-4444-8444-444444444444';
const form = (values: Record<string, string>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};

beforeEach(() => {
  vi.resetAllMocks();
  rpc.mockResolvedValue({ data: ID, error: null });
});

describe('drivers', () => {
  it('adds a driver through fleet-driver-create', async () => {
    invoke.mockResolvedValue({
      data: { data: { driver_id: ID, full_name: 'Juma', phone: '+255712345678' } },
      error: null,
    });
    const state = await actions.addDriverAction(
      { status: 'idle' },
      form({
        fleet_id: FLEET,
        full_name: 'Juma',
        phone: '+255 712 345 678',
        licence_number: 'DL-1',
        licence_expiry: '2030-01-01',
      }),
    );
    expect(requireArea).toHaveBeenCalledWith('fleets');
    expect(invoke).toHaveBeenCalledWith('fleet-driver-create', {
      body: {
        fleet_id: FLEET,
        full_name: 'Juma',
        phone: '+255712345678',
        licence_number: 'DL-1',
        licence_expiry: '2030-01-01',
      },
    });
    expect(state).toEqual({
      status: 'created',
      driverId: ID,
      fullName: 'Juma',
      phone: '+255712345678',
    });
  });

  it('points at the phone when it is already on SafeShift', async () => {
    invoke.mockResolvedValue({
      data: null,
      error: new Error('This phone number already has a SafeShift account.'),
    });
    const state = await actions.addDriverAction(
      { status: 'idle' },
      form({
        fleet_id: FLEET,
        full_name: 'Juma',
        phone: '+255712345678',
        licence_number: 'DL-1',
        licence_expiry: '2030-01-01',
      }),
    );
    expect(state).toMatchObject({ status: 'error', field: 'phone' });
  });

  it('requires the licence, as the driver app does', async () => {
    const state = await actions.addDriverAction(
      { status: 'idle' },
      form({ fleet_id: FLEET, full_name: 'Juma', phone: '+255712345678' }),
    );
    expect(state).toMatchObject({ status: 'error', field: 'licence_number' });
    expect(invoke).not.toHaveBeenCalled();
  });

  it('checks the phone format before calling the server', async () => {
    const state = await actions.addDriverAction(
      { status: 'idle' },
      form({ fleet_id: FLEET, full_name: 'Juma', phone: '0712345678' }),
    );
    expect(state).toMatchObject({ status: 'error', field: 'phone' });
    expect(invoke).not.toHaveBeenCalled();
  });

  it('removes a driver and returns to the drivers list, never to another site', async () => {
    await expect(
      actions.removeDriverAction(
        form({
          fleet_id: FLEET,
          driver_id: ID,
          reason: 'Left',
          back: `/fleet/drivers/${ID}?fleet=${FLEET}`,
        }),
      ),
    ).rejects.toThrow(`REDIRECT /fleet/drivers?fleet=${FLEET}&done=`);
    expect(rpc).toHaveBeenCalledWith('fleet_remove_driver', {
      p_fleet: FLEET,
      p_driver: ID,
      p_reason: 'Left',
    });
    await expect(
      actions.removeDriverAction(
        form({ fleet_id: FLEET, driver_id: ID, reason: 'Left', back: 'https://evil.example/x' }),
      ),
    ).rejects.toThrow(/REDIRECT \/fleet\?done=/);
  });

  it('shows the database refusal in plain words', async () => {
    rpc.mockResolvedValue({
      data: null,
      error: { message: 'This driver is on a job. Remove them once it is finished' },
    });
    await expect(
      actions.removeDriverAction(
        form({ fleet_id: FLEET, driver_id: ID, reason: 'Left', back: '/fleet/drivers' }),
      ),
    ).rejects.toThrow(/failed=This\+driver\+is\+on\+a\+job/);
  });
});

describe('vehicles', () => {
  it('adds a vehicle with its details', async () => {
    const state = await actions.addVehicleAction(
      { status: 'idle' },
      form({
        fleet_id: FLEET,
        vehicle_type_id: ID,
        registration_number: 't 123 abc',
        capacity_kg: '3000',
        year: '2019',
        color: 'White',
      }),
    );
    expect(rpc).toHaveBeenCalledWith(
      'fleet_add_vehicle',
      expect.objectContaining({
        p_fleet: FLEET,
        p_vehicle_type: ID,
        p_registration: 'T 123 ABC',
        p_capacity_kg: 3000,
        p_year: 2019,
      }),
    );
    expect(state).toEqual({ status: 'created', vehicleId: ID, registration: 'T 123 ABC' });
  });

  it('points at the registration when it is already on SafeShift', async () => {
    rpc.mockResolvedValue({
      data: null,
      error: {
        code: '23505',
        message: 'A vehicle with this registration number is already on SafeShift',
      },
    });
    const state = await actions.addVehicleAction(
      { status: 'idle' },
      form({
        fleet_id: FLEET,
        vehicle_type_id: ID,
        registration_number: 'T 1',
        capacity_kg: '10',
        year: '2019',
        color: 'White',
      }),
    );
    expect(state).toMatchObject({ status: 'error', field: 'registration_number' });
  });

  it('unassigns when no driver is chosen', async () => {
    await expect(
      actions.assignVehicleAction(
        form({ fleet_id: FLEET, vehicle_id: ID, driver_id: '', back: '/fleet/vehicles' }),
      ),
    ).rejects.toThrow(/Vehicle\+unassigned/);
    expect(rpc).toHaveBeenCalledWith('fleet_unassign_vehicle', { p_fleet: FLEET, p_vehicle: ID });
  });
});

describe('documents and details', () => {
  it('records an uploaded document', async () => {
    const result = await actions.addDocumentAction({
      fleetId: FLEET,
      kind: 'vehicle',
      subjectId: ID,
      documentTypeId: ID,
      filePath: `${ID}/1_reg.pdf`,
      mimeType: 'application/pdf',
      size: 10,
      expiresAt: '2030-01-01',
      issuedAt: 'not a date',
      issuer: ' Jubilee Insurance ',
    });
    expect(result).toEqual({ ok: true });
    expect(rpc).toHaveBeenCalledWith(
      'fleet_add_document',
      expect.objectContaining({
        p_kind: 'vehicle',
        p_file_path: `${ID}/1_reg.pdf`,
        p_expires_at: '2030-01-01',
        p_issued_at: null,
      }),
    );
  });

  it('saves the fleet details', async () => {
    await expect(
      actions.updateFleetProfileAction(
        form({ fleet_id: FLEET, payout_phone: '+255700000003', back: '/fleet/settings' }),
      ),
    ).rejects.toThrow(/done=Fleet\+details\+saved/);
    expect(rpc).toHaveBeenCalledWith(
      'fleet_update_profile',
      expect.objectContaining({ p_payout_phone: '+255700000003' }),
    );
  });
});

describe('fleet helpers', () => {
  it('takes whole East Africa days and never an inverted period', () => {
    const p = periodRange('2026-11-01', '2026-11-30');
    expect(p.from).toBe('2026-10-31T21:00:00.000Z');
    expect(p.to).toBe('2026-11-30T21:00:00.000Z');
    expect(periodRange('2026-11-10', '2026-11-01').label).toBe('2026-11-10 to 2026-11-10');
  });

  it('keeps the chosen fleet on links', () => {
    expect(fleetHref('/fleet/jobs', `?fleet=${FLEET}`, { scope: 'all' })).toBe(
      `/fleet/jobs?fleet=${FLEET}&scope=all`,
    );
    expect(fleetHref('/fleet/jobs', '')).toBe('/fleet/jobs');
  });
});
