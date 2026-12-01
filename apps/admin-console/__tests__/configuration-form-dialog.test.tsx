import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';

import { ConfigurationFormDialog } from '@/components/configuration/configuration-form-dialog';
import { cities, regions, vehicleTypes } from '@/lib/configuration/resources';
import { toView } from '@/lib/configuration/view';

const resourceView = toView(vehicleTypes);

type SubmitFn = (values: Record<string, unknown>) => Promise<{ success: boolean }>;

const options = {
  countries: [
    { value: 'tz', label: 'Tanzania', secondary: 'TZ' },
    { value: 'ke', label: 'Kenya', secondary: 'KE' },
  ],
  vehicle_equipment: [{ value: 'tail_lift', label: 'Tail lift' }],
};

const initialValues = {
  country_id: 'tz',
  code: 'pickup_van',
  name: 'Pickup van',
  description: '',
  icon_url: '',
  capacity_kg_min: 500,
  capacity_kg_max: 1500,
  capacity_m3_min: null,
  capacity_m3_max: null,
  max_dimensions_cm: null,
  number_of_wheels: 4,
  requires_special_licence: false,
  requires_equipment: [],
  display_order: 1,
  is_active: true,
};

function renderDialog(
  overrides: Partial<React.ComponentProps<typeof ConfigurationFormDialog>> = {},
) {
  const props = {
    open: true,
    title: 'New Vehicle Type',
    fields: resourceView.fields,
    crossRules: resourceView.crossRules,
    options,
    initialValues,
    onSubmit: vi.fn<SubmitFn>(async () => ({ success: true })),
    onClose: vi.fn(),
    ...overrides,
  };
  const rendered = render(<ConfigurationFormDialog {...props} />);
  return { ...rendered, props };
}

describe('ConfigurationFormDialog', () => {
  it('renders the fields of the resource with their values', () => {
    renderDialog();

    expect(screen.getByLabelText('Code')).toHaveValue('pickup_van');
    expect(screen.getByLabelText('Name')).toHaveValue('Pickup van');
    expect(screen.getByLabelText('Minimum capacity (kg)')).toHaveValue(500);
    expect(screen.getByLabelText('Applies to')).toHaveValue('tz');
  });

  it('shows the required fields and the optional ones', () => {
    renderDialog();

    expect(screen.getByLabelText('Code')).toBeRequired();
    expect(screen.getByLabelText('Name')).toBeRequired();
    expect(screen.getByLabelText('Description')).not.toBeRequired();
  });

  it('refuses to submit without the required fields', async () => {
    const user = userEvent.setup();
    const { props } = renderDialog({
      initialValues: { ...initialValues, code: '', name: '' },
    });

    await user.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText('Code is required.')).toBeInTheDocument();
    expect(screen.getByText('Name is required.')).toBeInTheDocument();
    expect(props.onSubmit).not.toHaveBeenCalled();
  });

  it('refuses a maximum capacity below the minimum', async () => {
    const user = userEvent.setup();
    const { props } = renderDialog();

    const min = screen.getByLabelText('Minimum capacity (kg)');
    await user.clear(min);
    await user.type(min, '2000');

    await user.click(screen.getByRole('button', { name: 'Save' }));

    expect(
      await screen.findByText('Maximum capacity must not be smaller than the minimum.'),
    ).toBeInTheDocument();
    expect(props.onSubmit).not.toHaveBeenCalled();
  });

  it('refuses a capacity of zero', async () => {
    const user = userEvent.setup();
    const { props } = renderDialog();

    const min = screen.getByLabelText('Minimum capacity (kg)');
    await user.clear(min);
    await user.type(min, '0');

    await user.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText(/must be at least 1/i)).toBeInTheDocument();
    expect(props.onSubmit).not.toHaveBeenCalled();
  });

  it('submits the values when the form is valid', async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn<SubmitFn>(async () => ({ success: true }));
    const onClose = vi.fn();
    renderDialog({ onClose, onSubmit });

    await user.click(screen.getByRole('button', { name: 'Save' }));

    await waitFor(() => expect(onSubmit).toHaveBeenCalledTimes(1));
    expect(onSubmit.mock.calls[0][0]).toMatchObject({
      code: 'pickup_van',
      name: 'Pickup van',
      capacity_kg_min: 500,
    });
    await waitFor(() => expect(onClose).toHaveBeenCalled());
  });

  it('shows the error the server returned', async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn(async () => ({
      success: false,
      error: 'Another vehicle type already uses this code in this country.',
    }));
    const onClose = vi.fn();
    renderDialog({ onClose, onSubmit });

    await user.click(screen.getByRole('button', { name: 'Save' }));

    expect(
      await screen.findByText('Another vehicle type already uses this code in this country.'),
    ).toBeInTheDocument();
    expect(onClose).not.toHaveBeenCalled();
  });

  it('shows the field errors the server returned', async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn(async () => ({
      success: false,
      error: 'Please correct the highlighted fields.',
      fieldErrors: { code: 'This code is already taken.' },
    }));
    renderDialog({ onSubmit });

    await user.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText('This code is already taken.')).toBeInTheDocument();
  });

  it('makes a required choice explicit, even when the list has one option', async () => {
    // With a single country the browser used to show it as chosen while the
    // value was empty, so saving a region said "Country is required".
    const view = toView(regions);
    const onSubmit = vi.fn<SubmitFn>(async () => ({ success: true }));
    renderDialog({
      title: 'New Region',
      fields: view.fields,
      crossRules: view.crossRules,
      options: { countries: [{ value: 'tz', label: 'Tanzania', secondary: 'TZ' }] },
      initialValues: { country_id: null, name: '', code: '', is_active: true },
      onSubmit,
    });
    const user = userEvent.setup();
    const country = screen.getByLabelText(/^Country/) as HTMLSelectElement;
    expect(country.value).toBe('');
    expect(country.selectedOptions[0].textContent).toMatch(/Choose country/);

    await user.selectOptions(country, 'tz');
    await user.type(screen.getByLabelText(/^Region name/), 'Dar es Salaam');
    await user.click(screen.getByRole('button', { name: /save|create/i }));

    await waitFor(() => expect(onSubmit).toHaveBeenCalled());
    expect(onSubmit.mock.calls[0][0]).toMatchObject({ country_id: 'tz', name: 'Dar es Salaam' });
  });

  it('offers only the regions of the chosen country, and forgets the region when the country changes', async () => {
    const view = toView(cities);
    renderDialog({
      title: 'New City',
      fields: view.fields,
      crossRules: view.crossRules,
      options: {
        countries: [
          { value: 'tz', label: 'Tanzania' },
          { value: 'ke', label: 'Kenya' },
        ],
        regions: [
          { value: 'r-mwanza', label: 'Mwanza', meta: { country_id: 'tz' } },
          { value: 'r-nairobi', label: 'Nairobi', meta: { country_id: 'ke' } },
        ],
        admin_districts: [
          { value: 'TZ1903', label: 'Nyamagana', meta: { region_id: 'r-mwanza' } },
          { value: 'KE047001', label: 'Westlands', meta: { region_id: 'r-nairobi' } },
        ],
      },
      initialValues: {
        country_id: null,
        region_id: null,
        reference_codes: [],
        name: '',
        is_active: true,
      },
    });
    const user = userEvent.setup();
    const region = () => screen.getByLabelText(/^Region/) as HTMLSelectElement;
    const names = () => [...region().options].map((o) => o.textContent);

    await user.selectOptions(screen.getByLabelText(/^Country/), 'tz');
    expect(names()).toEqual(expect.arrayContaining(['Mwanza']));
    expect(names()).not.toContain('Nairobi');
    await user.selectOptions(region(), 'r-mwanza');
    expect(screen.getByText('Nyamagana')).toBeInTheDocument();
    expect(screen.queryByText('Westlands')).toBeNull();

    await user.selectOptions(screen.getByLabelText(/^Country/), 'ke');
    expect(region().value).toBe('');
    expect(names()).not.toContain('Mwanza');
  });

  it('fills a city’s official district, centre and joined boundary before saving', async () => {
    const user = userEvent.setup();
    const previewCityShape = vi.fn(async ({ districtCodes }: { districtCodes: string[] }) => ({
      success: true as const,
      data:
        districtCodes.length === 1
          ? {
              name: 'Nyamagana',
              timezone: 'Africa/Dar_es_Salaam',
              latitude: -2.516667,
              longitude: 32.9,
              boundary: 'POLYGON((32.8 -2.6,33 -2.6,33 -2.4,32.8 -2.6))',
              referenceCodes: ['TZ1903'],
            }
          : {
              timezone: 'Africa/Dar_es_Salaam',
              latitude: -2.5,
              longitude: 32.95,
              boundary: 'MULTIPOLYGON(((32.8 -2.6,33.1 -2.6,33.1 -2.4,32.8 -2.6)))',
              referenceCodes: ['TZ1903', 'TZ1906'],
            },
    }));
    const view = toView(cities);
    renderDialog({
      title: 'New City',
      fields: view.fields,
      crossRules: view.crossRules,
      previewCityShape,
      options: {
        countries: [{ value: 'tz', label: 'Tanzania' }],
        regions: [{ value: 'r-mwanza', label: 'Mwanza', meta: { country_id: 'tz' } }],
        admin_districts: [
          {
            value: 'TZ1903',
            label: 'Nyamagana',
            meta: {
              region_id: 'r-mwanza',
              country_iso_code: 'TZ',
              region_reference_code: 'TZ19',
              timezone: 'Africa/Dar_es_Salaam',
            },
          },
          {
            value: 'TZ1906',
            label: 'Ilemela',
            meta: {
              region_id: 'r-mwanza',
              country_iso_code: 'TZ',
              region_reference_code: 'TZ19',
              timezone: 'Africa/Dar_es_Salaam',
            },
          },
        ],
        iso_timezones: [{ value: 'Africa/Dar_es_Salaam', label: 'Africa/Dar_es_Salaam' }],
      },
      initialValues: {
        country_id: null,
        region_id: null,
        reference_codes: [],
        name: '',
        timezone: null,
        latitude: null,
        longitude: null,
        boundary: '',
        config: {},
        is_active: true,
      },
    });

    await user.selectOptions(screen.getByLabelText(/^Country/), 'tz');
    await user.selectOptions(screen.getByLabelText(/^Region/), 'r-mwanza');
    await user.click(screen.getByRole('checkbox', { name: /Nyamagana/ }));

    await waitFor(() =>
      expect(previewCityShape).toHaveBeenCalledWith({
        countryIsoCode: 'TZ',
        regionReferenceCode: 'TZ19',
        timezone: 'Africa/Dar_es_Salaam',
        districtCodes: ['TZ1903'],
      }),
    );
    expect(screen.getByLabelText('City name')).toHaveValue('Nyamagana');
    expect(screen.getByLabelText('Latitude')).toHaveValue(-2.516667);
    expect(screen.getByLabelText('Longitude')).toHaveValue(32.9);
    expect(screen.getByLabelText('Boundary (WKT)')).toHaveValue(
      'POLYGON((32.8 -2.6,33 -2.6,33 -2.4,32.8 -2.6))',
    );
    expect(screen.getByLabelText('Time zone')).toHaveValue('Africa/Dar_es_Salaam');

    await user.click(screen.getByRole('checkbox', { name: /Ilemela/ }));
    await waitFor(() =>
      expect(previewCityShape).toHaveBeenLastCalledWith({
        countryIsoCode: 'TZ',
        regionReferenceCode: 'TZ19',
        timezone: 'Africa/Dar_es_Salaam',
        districtCodes: ['TZ1903', 'TZ1906'],
      }),
    );
    expect(screen.getByLabelText('City name')).toHaveValue('');
    expect(screen.getByLabelText('Latitude')).toHaveValue(-2.5);
    expect(screen.getByLabelText('Longitude')).toHaveValue(32.95);
    expect(screen.getByLabelText('Boundary (WKT)')).toHaveValue(
      'MULTIPOLYGON(((32.8 -2.6,33.1 -2.6,33.1 -2.4,32.8 -2.6)))',
    );
  });

  it('closes without saving when the operator cancels', async () => {
    const user = userEvent.setup();
    const { props } = renderDialog();

    await user.click(screen.getByRole('button', { name: 'Cancel' }));

    expect(props.onClose).toHaveBeenCalled();
    expect(props.onSubmit).not.toHaveBeenCalled();
  });

  it('only shows the equipment that the catalogue offers', async () => {
    const user = userEvent.setup();
    renderDialog();

    await user.click(screen.getByRole('checkbox', { name: /Tail lift/ }));

    expect(screen.getByRole('checkbox', { name: /Tail lift/ })).toBeChecked();
  });

  it('shows the country scope of the row', () => {
    renderDialog();

    const select = screen.getByLabelText('Applies to') as HTMLSelectElement;
    expect(select.options[0].textContent).toBe('All countries');
    expect(select.options[1].textContent).toBe('Tanzania — TZ');
  });
});
