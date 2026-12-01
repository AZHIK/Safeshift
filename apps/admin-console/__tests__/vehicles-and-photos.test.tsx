import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpc, requireArea, access } = vi.hoisted(() => ({
  rpc: vi.fn(),
  requireArea: vi.fn(),
  access: { allowed: () => true, blocked: new Map<string, string>(), canManage: true },
}));
vi.mock('@/lib/supabase/server', () => ({ createClient: async () => ({ rpc }) }));
vi.mock('@/lib/guard', () => ({ requireArea }));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn() }));
vi.mock('next/navigation', () => ({
  redirect: (url: string) => {
    throw new Error(`REDIRECT ${url}`);
  },
  useRouter: () => ({ refresh: vi.fn() }),
}));
vi.mock('@/lib/data-records', async (orig) => ({
  ...(await orig<typeof import('@/lib/data-records')>()),
  getRecordAccess: async () => access,
}));
vi.mock('@/app/(console)/fleet/actions', () => ({
  setDriverPhotoAction: vi.fn(),
  addVehiclePhotosAction: vi.fn(),
}));
vi.mock('@/lib/supabase/client', () => ({ getBrowserClient: vi.fn() }));

const { RecordActions } = await import('@/components/record-actions');
const { setVehicleActiveAction } = await import('@/app/(console)/vehicles/actions');
const { checkPhotos } = await import('@/app/(console)/fleet/photos');

const ID = '22222222-2222-4222-8222-222222222222';
const form = (values: Record<string, string>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};

beforeEach(() => {
  vi.clearAllMocks();
  rpc.mockResolvedValue({ data: null, error: null });
});

describe('row menu', () => {
  const labels = async (props: Parameters<typeof RecordActions>[0]) => {
    const element = await RecordActions(props);
    return (element.props.items as { label: string }[]).map((item) => item.label);
  };

  it('offers one way to view a row, never "View details" and "View all fields" together', async () => {
    const withPage = await labels({ table: 'jobs', id: ID, viewHref: `/jobs/${ID}` });
    expect(withPage.filter((l) => /^View/.test(l))).toEqual(['View details']);
    const withoutPage = await labels({ table: 'cities', id: ID });
    expect(withoutPage.filter((l) => /^View/.test(l))).toEqual(['View']);
    expect(withoutPage).toContain('Edit');
  });
});

describe('vehicles', () => {
  it('retires a vehicle with a reason and returns to the filtered list', async () => {
    await expect(
      setVehicleActiveAction(
        form({
          vehicle_id: ID,
          active: 'false',
          reason: 'Written off',
          back: '/vehicles?owner=fleet',
        }),
      ),
    ).rejects.toThrow('REDIRECT /vehicles?owner=fleet&done=Vehicle+retired.');
    expect(requireArea).toHaveBeenCalledWith('vehicles');
    expect(rpc).toHaveBeenCalledWith('admin_set_vehicle_active', {
      p_vehicle: ID,
      p_active: false,
      p_reason: 'Written off',
    });
  });

  it('never returns outside the vehicle pages', async () => {
    await expect(
      setVehicleActiveAction(
        form({ vehicle_id: ID, active: 'true', back: 'https://evil.example/' }),
      ),
    ).rejects.toThrow(/REDIRECT \/vehicles\?done=/);
  });
});

describe('photos', () => {
  const photo = (type = 'image/jpeg', size = 10) =>
    new File([new Uint8Array(size)], 'p.jpg', { type });

  it('requires a photo, and only JPG, PNG or WebP up to 5 MB', () => {
    expect(checkPhotos([], 'Profile photo', true)).toEqual(['Profile photo: add a photo.']);
    expect(checkPhotos([photo('application/pdf')], 'Vehicle photos', true)).toEqual([
      'Vehicle photos: use a JPG, PNG or WebP photo.',
    ]);
    expect(checkPhotos([photo('image/png', 6 * 1024 * 1024)], 'Vehicle photos', true)).toEqual([
      'Vehicle photos: each photo must be 5 MB or less.',
    ]);
    expect(checkPhotos([photo(), photo('image/webp')], 'Vehicle photos', true)).toEqual([]);
  });
});
