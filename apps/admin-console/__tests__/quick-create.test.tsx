import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpc, canQuickCreate, revalidatePath, actions } = vi.hoisted(() => ({
  rpc: vi.fn(),
  canQuickCreate: vi.fn(),
  revalidatePath: vi.fn(),
  actions: {
    loadQuickCreateForm: vi.fn(),
    quickCreateRecord: vi.fn(),
    quickCreatableTables: vi.fn(),
  },
}));
vi.mock('@/lib/supabase/server', () => ({ createClient: async () => ({ rpc }) }));
vi.mock('next/cache', () => ({ revalidatePath }));
vi.mock('@/lib/data-records', async (orig) => ({
  ...(await orig<typeof import('@/lib/data-records')>()),
  canQuickCreate,
}));

const id = '00000000-0000-4000-8000-000000000001';
const columns = [
  {
    column_name: 'id',
    data_type: 'uuid',
    is_nullable: false,
    has_default: true,
    is_primary_key: true,
    is_generated: false,
    references_table: null,
    enum_values: null,
  },
  {
    column_name: 'name',
    data_type: 'text',
    is_nullable: false,
    has_default: false,
    is_primary_key: false,
    is_generated: false,
    references_table: null,
    enum_values: null,
  },
  {
    column_name: 'notes',
    data_type: 'text',
    is_nullable: true,
    has_default: false,
    is_primary_key: false,
    is_generated: false,
    references_table: null,
    enum_values: null,
  },
];
const form = (values: Record<string, string>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};

describe('quick-create actions', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    canQuickCreate.mockResolvedValue(true);
    rpc.mockImplementation(async (name: string) => {
      if (name === 'admin_record_columns') return { data: columns, error: null };
      if (name === 'admin_record_insert') return { data: { id, name: 'Arusha' }, error: null };
      if (name === 'admin_record_display') return { data: { [id]: 'Arusha' }, error: null };
      return { data: null, error: null };
    });
  });

  it('adds the row and returns it as a choice', async () => {
    const { quickCreateRecord } = await import('@/app/(console)/data/quick-create');
    await expect(
      quickCreateRecord('cities', form({ 'f:name': 'Arusha', 'f:notes': '' })),
    ).resolves.toEqual({
      ok: true,
      option: { value: id, label: 'Arusha' },
    });
    expect(rpc).toHaveBeenCalledWith('admin_record_insert', {
      p_table: 'cities',
      p_values: { name: 'Arusha' },
    });
  });

  it('refuses tables the caller may not add to before touching the database', async () => {
    canQuickCreate.mockResolvedValue(false);
    const { quickCreateRecord, loadQuickCreateForm } =
      await import('@/app/(console)/data/quick-create');
    await expect(quickCreateRecord('profiles', form({}))).resolves.toMatchObject({ ok: false });
    await expect(loadQuickCreateForm('profiles')).resolves.toMatchObject({ ok: false });
    expect(rpc).not.toHaveBeenCalled();
  });

  it('returns the database error instead of throwing', async () => {
    rpc.mockImplementation(async (name: string) =>
      name === 'admin_record_columns'
        ? { data: columns, error: null }
        : { data: null, error: { message: 'duplicate name' } },
    );
    const { quickCreateRecord } = await import('@/app/(console)/data/quick-create');
    await expect(quickCreateRecord('cities', form({ 'f:name': 'Dar' }))).resolves.toEqual({
      ok: false,
      error: 'duplicate name',
    });
  });

  it('only answers for table names', async () => {
    const { quickCreatableTables } = await import('@/app/(console)/data/quick-create');
    await expect(quickCreatableTables(['cities', 'bad name!', 'cities'])).resolves.toEqual([
      'cities',
    ]);
    expect(canQuickCreate).toHaveBeenCalledTimes(1);
  });
});

describe('QuickCreateButton', () => {
  beforeEach(() => {
    vi.resetModules();
    vi.doMock('@/app/(console)/data/quick-create', () => actions);
    vi.doMock('@/app/(console)/data/actions', () => ({ searchReferenceAction: vi.fn() }));
    actions.loadQuickCreateForm.mockResolvedValue({ ok: true, columns, references: {} });
    actions.quickCreateRecord.mockResolvedValue({
      ok: true,
      option: { value: id, label: 'Arusha' },
    });
  });

  it('names the record in singular', async () => {
    const { recordNoun } = await import('@/components/quick-create');
    expect(recordNoun('cities')).toBe('city');
    expect(recordNoun('vehicle_types')).toBe('vehicle type');
    expect(recordNoun('countries')).toBe('country');
    expect(recordNoun('addresses')).toBe('address');
  });

  it('opens a form without the generated key, saves, and hands back the new choice', async () => {
    const { QuickCreateButton } = await import('@/components/quick-create');
    const onCreated = vi.fn();
    render(<QuickCreateButton table="cities" onCreated={onCreated} />);
    fireEvent.click(screen.getByRole('button', { name: 'Add a new city' }));
    const name = await screen.findByLabelText('Name');
    expect(screen.queryByLabelText(/Id/)).toBeNull();
    fireEvent.change(name, { target: { value: 'Arusha' } });
    fireEvent.click(screen.getByRole('button', { name: 'Add city' }));
    await waitFor(() => expect(onCreated).toHaveBeenCalledWith({ value: id, label: 'Arusha' }));
    expect((actions.quickCreateRecord.mock.calls[0][1] as FormData).get('f:name')).toBe('Arusha');
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('keeps the dialog open with the error when saving fails', async () => {
    actions.quickCreateRecord.mockResolvedValue({ ok: false, error: 'duplicate name' });
    const { QuickCreateButton } = await import('@/components/quick-create');
    const onCreated = vi.fn();
    render(<QuickCreateButton table="cities" onCreated={onCreated} />);
    fireEvent.click(screen.getByRole('button', { name: 'Add a new city' }));
    fireEvent.change(await screen.findByLabelText('Name'), { target: { value: 'Dar' } });
    fireEvent.click(screen.getByRole('button', { name: 'Add city' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('duplicate name');
    expect(onCreated).not.toHaveBeenCalled();
  });

  it('does not submit the form the dropdown sits in', async () => {
    const { QuickCreateButton } = await import('@/components/quick-create');
    const outer = vi.fn((e: React.FormEvent) => e.preventDefault());
    render(
      <form onSubmit={outer}>
        <QuickCreateButton table="cities" onCreated={() => {}} />
      </form>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Add a new city' }));
    fireEvent.change(await screen.findByLabelText('Name'), { target: { value: 'Arusha' } });
    fireEvent.click(screen.getByRole('button', { name: 'Add city' }));
    await waitFor(() => expect(actions.quickCreateRecord).toHaveBeenCalled());
    expect(outer).not.toHaveBeenCalled();
  });

  it('puts the new choice into a plain select and selects it', async () => {
    const { chooseInSelect } = await import('@/components/quick-create');
    render(
      <select id="s" defaultValue="a">
        <option value="a">A</option>
      </select>,
    );
    chooseInSelect('s', { value: id, label: 'Arusha' });
    const select = document.getElementById('s') as HTMLSelectElement;
    expect(select.value).toBe(id);
    expect(select.selectedOptions[0].textContent).toBe('Arusha');
  });

  it('shows the + only when the server says the table may be added to', async () => {
    actions.quickCreatableTables.mockImplementation(async (tables: string[]) =>
      tables.filter((t) => t === 'cities'),
    );
    const { QuickAddButton } = await import('@/components/quick-create');
    render(
      <>
        <QuickAddButton table="cities" selectId="x" />
        <QuickAddButton table="payments" selectId="y" />
      </>,
    );
    expect(await screen.findByRole('button', { name: 'Add a new city' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Add a new payment' })).toBeNull();
  });
});

describe('ReferenceSelect with a +', () => {
  beforeEach(() => {
    vi.resetModules();
    vi.doMock('@/app/(console)/data/quick-create', () => actions);
    actions.loadQuickCreateForm.mockResolvedValue({ ok: true, columns, references: {} });
    actions.quickCreateRecord.mockResolvedValue({
      ok: true,
      option: { value: id, label: 'Arusha' },
    });
  });

  it('adds the new row to its choices and selects it', async () => {
    const { ReferenceSelect } = await import('@/components/reference-select');
    render(
      <ReferenceSelect
        id="f"
        name="f:city_id"
        table="pricing_plans"
        column="city_id"
        choices={{ options: [{ value: 'c1', label: 'Dar' }], more: false, createTable: 'cities' }}
        defaultValue=""
        required={false}
        blankLabel="None"
        search={vi.fn()}
      />,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Add a new city' }));
    fireEvent.change(await screen.findByLabelText('Name'), { target: { value: 'Arusha' } });
    fireEvent.click(screen.getByRole('button', { name: 'Add city' }));
    await waitFor(() => expect((document.getElementById('f') as HTMLSelectElement).value).toBe(id));
  });

  it('shows no + when the table may not be added to', async () => {
    const { ReferenceSelect } = await import('@/components/reference-select');
    render(
      <ReferenceSelect
        id="f"
        name="f:owner_profile_id"
        table="fleets"
        column="owner_profile_id"
        choices={{ options: [], more: false, createTable: null }}
        defaultValue=""
        required
        blankLabel="Choose…"
        search={vi.fn()}
      />,
    );
    expect(screen.queryByRole('button', { name: /Add a new/ })).toBeNull();
  });
});
