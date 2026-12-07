'use client';

import { useEffect, useMemo, useRef, useState } from 'react';

import { QuickAddButton } from '@/components/quick-create';
import { applyCrossRules, isFieldVisible, validateField } from '@/lib/configuration/validation';
import { publicIconUrl, uploadIcon, validateIconFile } from '@/lib/configuration/icons';
import type {
  ConfigCrossRule,
  ConfigField,
  ConfigFieldValues,
  ConfigOption,
  CityShapePreviewInput,
  CityShapePreviewResult,
} from '@/lib/configuration/types';
import { getBrowserClient } from '@/lib/supabase/client';

import { TemplatePreview } from './template-preview';

/**
 * Option lists whose values are the ids of a table's rows, so a "+" beside
 * the field can add a new row there. Lists keyed by a code are left out.
 */
const OPTION_TABLES: Record<string, string> = {
  // Countries, currencies, languages, regions and cities are left out: they
  // come from reference data (ISO standards, official boundaries) and are
  // added only on their own pages, where the server checks them.
  service_zones: 'service_zones',
  neighborhoods: 'neighborhoods',
  vehicle_types: 'vehicle_types',
  vehicle_makes: 'vehicle_makes',
  cargo_categories: 'cargo_categories',
  cargo_root_categories: 'cargo_categories',
  cargo_types: 'cargo_types',
  fleets: 'fleets',
};

export type FormSubmitResult = {
  success: boolean;
  error?: string;
  fieldErrors?: Record<string, string>;
};

export type ProfileHit = {
  id: string;
  name: string;
  email: string;
};

/** The empty option of a select that may hold no value. */
function emptyLabel(field: ConfigField): string {
  if (field.optionsKey === 'countries') return 'All countries';
  if (field.optionsKey === 'cities') return 'All cities';
  if (field.optionsKey === 'vehicle_types') return 'No vehicle type linked';
  return '—';
}

/**
 * The create and edit form.
 *
 * One dialog serves both jobs: the edit dialog opens with the row's values
 * already filled in. Field-level errors come from the shared validator, and
 * the server's own validation is merged in when it returns field errors.
 */
export function ConfigurationFormDialog({
  open,
  title,
  description,
  fields,
  options,
  initialValues,
  onSubmit,
  onClose,
  searchProfiles,
  preview,
  crossRules,
  previewCityShape,
}: {
  open: boolean;
  title: string;
  description?: string;
  fields: ConfigField[];
  options: Record<string, ConfigOption[]>;
  initialValues: ConfigFieldValues;
  onSubmit: (values: ConfigFieldValues) => Promise<FormSubmitResult>;
  onClose: () => void;
  searchProfiles?: (query: string) => Promise<ProfileHit[]>;
  preview?: { titleField: string; bodyField: string; variablesField?: string };
  crossRules?: ConfigCrossRule[];
  /**
   * Cities are assembled from one or more official districts. This server
   * action derives the union, centre and default time zone without shipping
   * the boundary JSON to the browser.
   */
  previewCityShape?: (input: CityShapePreviewInput) => Promise<CityShapePreviewResult>;
}) {
  const [values, setValues] = useState<ConfigFieldValues>(initialValues);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [serverError, setServerError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [profileQuery, setProfileQuery] = useState(() => {
    const profileField = fields.find((field) => field.type === 'profile');
    if (!profileField) return '';
    const chosen = initialValues[profileField.name] as string | null;
    if (!chosen) return '';
    return String(initialValues.profile_label ?? chosen);
  });
  const [profileHits, setProfileHits] = useState<ProfileHit[]>([]);
  const [uploadingField, setUploadingField] = useState<string | null>(null);
  const [cityPreviewing, setCityPreviewing] = useState(false);
  const autoCityName = useRef<string | null>(null);
  // Choices added with a "+" beside a field, by options list.
  const [addedOptions, setAddedOptions] = useState<Record<string, ConfigOption[]>>({});

  useEffect(() => {
    if (!open || !searchProfiles || profileQuery.trim().length < 2) return;
    let cancelled = false;
    const timer = setTimeout(async () => {
      const hits = await searchProfiles(profileQuery.trim());
      if (!cancelled) setProfileHits(hits);
    }, 250);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [open, profileQuery, searchProfiles]);

  const cityCountryId = String(values.country_id ?? '');
  const cityRegionId = String(values.region_id ?? '');
  const cityDistrictKey = Array.isArray(values.reference_codes)
    ? values.reference_codes.map(String).join('|')
    : '';
  const cityDistrictMetadata = useMemo(() => {
    const firstDistrict = cityDistrictKey ? cityDistrictKey.split('|')[0] : '';
    return (options.admin_districts ?? []).find((option) => option.value === firstDistrict)?.meta;
  }, [cityDistrictKey, options]);
  const cityCountryIsoCode = String(cityDistrictMetadata?.country_iso_code ?? '');
  const cityRegionReferenceCode = String(cityDistrictMetadata?.region_reference_code ?? '');
  const cityTimezone = String(cityDistrictMetadata?.timezone ?? '');

  useEffect(() => {
    const districtCodes = cityDistrictKey ? cityDistrictKey.split('|') : [];
    if (
      !open ||
      !previewCityShape ||
      !cityCountryId ||
      !cityRegionId ||
      !cityCountryIsoCode ||
      !cityRegionReferenceCode ||
      !districtCodes.length
    ) {
      setCityPreviewing(false);
      return;
    }

    let cancelled = false;
    const input: CityShapePreviewInput = {
      countryIsoCode: cityCountryIsoCode,
      regionReferenceCode: cityRegionReferenceCode,
      timezone: cityTimezone || undefined,
      districtCodes,
    };
    const timer = setTimeout(async () => {
      setCityPreviewing(true);
      try {
        const result = await previewCityShape(input);
        if (cancelled) return;
        if (!result.success) {
          setErrors((current) => ({ ...current, reference_codes: result.error }));
          return;
        }
        setValues((current) => {
          // A slower request for an earlier checkbox state must never replace
          // a newer selection.
          const currentCodes = Array.isArray(current.reference_codes)
            ? current.reference_codes.map(String)
            : [];
          if (
            String(current.country_id ?? '') !== cityCountryId ||
            String(current.region_id ?? '') !== cityRegionId ||
            currentCodes.join('|') !== input.districtCodes.join('|')
          ) {
            return current;
          }

          const next: ConfigFieldValues = {
            ...current,
            reference_codes: result.data.referenceCodes,
            latitude: result.data.latitude,
            longitude: result.data.longitude,
            boundary: result.data.boundary,
          };
          // Preserve a name explicitly chosen by the operator. One official
          // district can name a city; a combined city cannot be named safely
          // from its component districts alone.
          if (result.data.name && (!current.name || current.name === autoCityName.current)) {
            next.name = result.data.name;
            autoCityName.current = result.data.name;
          } else if (!result.data.name && current.name === autoCityName.current) {
            next.name = '';
            autoCityName.current = null;
          }
          if (!current.timezone && (result.data.timezone || input.timezone)) {
            next.timezone = result.data.timezone ?? input.timezone;
          }
          return next;
        });
        setErrors((current) => {
          if (!current.reference_codes) return current;
          const next = { ...current };
          delete next.reference_codes;
          return next;
        });
      } catch {
        if (!cancelled) {
          setErrors((current) => ({
            ...current,
            reference_codes:
              'The city boundary could not be built. Try selecting the districts again.',
          }));
        }
      } finally {
        if (!cancelled) setCityPreviewing(false);
      }
    }, 150);

    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [
    cityCountryId,
    cityCountryIsoCode,
    cityDistrictKey,
    cityRegionId,
    cityRegionReferenceCode,
    cityTimezone,
    open,
    previewCityShape,
  ]);

  const visibleFields = useMemo(
    () => fields.filter((field) => isFieldVisible(field, values)),
    [fields, values],
  );

  if (!open) return null;

  /**
   * Fills the fields that depend on the one the operator just chose.
   *
   * The country form works this way: choosing a country from the catalogue
   * fills the name, the currency, the language, the phone code and the time
   * zone from the catalogue entry. The operator can still change any of them
   * afterwards.
   */
  const applyAutofill = (
    current: ConfigFieldValues,
    changedField: ConfigField,
    value: unknown,
  ): ConfigFieldValues => {
    const option = (options[changedField.optionsKey ?? ''] ?? []).find(
      (entry) => entry.value === String(value ?? ''),
    );
    const meta = option?.meta;
    if (!meta) return current;

    const next = { ...current };
    for (const field of fields) {
      const source = field.autofillFrom;
      if (!source) continue;
      const value = meta[source];
      if (value === undefined || value === null) continue;
      next[field.name] = value;
    }
    return next;
  };

  const setValue = (name: string, value: unknown) => {
    const changedField = fields.find((field) => field.name === name);
    setValues((current) => {
      const next: ConfigFieldValues = { ...current, [name]: value };
      // A choice that depends on this field (e.g. a region of the country)
      // no longer belongs once this field changes.
      if (current[name] !== value) {
        for (const field of fields) {
          if (field.optionsFilter?.field === name) {
            next[field.name] = field.type === 'multi-select' ? [] : null;
          }
        }
      }
      if (!changedField) return next;
      return applyAutofill(next, changedField, value);
    });
    setErrors((current) => {
      if (!current[name]) return current;
      const next = { ...current };
      delete next[name];
      return next;
    });
  };

  /**
   * Uploads an icon the operator picked from their computer.
   *
   * The file is stored in the public catalogue bucket, named after the row's
   * code, and the form field holds the stored path. Uploading replaces the
   * previous artwork under the same name, so an edit never leaves the old
   * file behind.
   */
  const handleFile = async (field: ConfigField, file: File | null) => {
    const upload = field.upload;
    if (!file || !upload) return;

    const invalid = validateIconFile(file);
    if (invalid) {
      setErrors((current) => ({ ...current, [field.name]: invalid }));
      return;
    }

    const fallbackName = file.name.replace(/\.[^.]+$/, '');
    const name = String(values[upload.nameFrom] ?? '').trim() || fallbackName;

    setUploadingField(field.name);
    setErrors((current) => {
      const next = { ...current };
      delete next[field.name];
      return next;
    });

    try {
      const result = await uploadIcon(
        getBrowserClient(),
        { bucket: upload.bucket, folder: upload.folder, name },
        file,
      );
      if ('error' in result) {
        setErrors((current) => ({ ...current, [field.name]: result.error }));
        return;
      }
      setValues((current) => ({
        ...current,
        [field.name]: result.path,
        [`${field.name}__url`]: result.publicUrl,
      }));
    } catch (caught) {
      setErrors((current) => ({
        ...current,
        [field.name]: caught instanceof Error ? caught.message : 'The icon could not be uploaded.',
      }));
    } finally {
      setUploadingField(null);
    }
  };

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault();
    setServerError(null);

    const nextErrors: Record<string, string> = {};
    for (const field of fields) {
      if (!isFieldVisible(field, values)) continue;
      const error = validateField(field, values[field.name], values);
      if (error) nextErrors[field.name] = error;
    }
    for (const [name, message] of Object.entries(applyCrossRules(crossRules, values))) {
      if (!nextErrors[name]) nextErrors[name] = message;
    }

    if (Object.keys(nextErrors).length > 0) {
      setErrors(nextErrors);
      return;
    }

    setSubmitting(true);
    try {
      const result = await onSubmit(values);
      if (result.success) {
        onClose();
        return;
      }
      setServerError(result.error ?? 'The record could not be saved.');
      if (result.fieldErrors) setErrors(result.fieldErrors);
    } finally {
      setSubmitting(false);
    }
  };

  const renderField = (field: ConfigField) => {
    const value = values[field.name];
    const error = errors[field.name];
    const filter = field.optionsFilter;
    const allLoadedOptions = field.options ?? options[field.optionsKey ?? ''] ?? [];
    const loadedOptions = allLoadedOptions.filter(
      (option) =>
        !filter ||
        String(option.meta?.[filter.metaKey] ?? '') === String(values[filter.field] ?? ''),
    );
    // Keep the saved selection visible while editing if its parent value is
    // temporarily missing or stale. Otherwise a valid region id has no
    // matching <option>, so the native select appears blank despite the city
    // row retaining region_id.
    const selectedOption = allLoadedOptions.find((option) => option.value === String(value ?? ''));
    if (selectedOption && !loadedOptions.some((option) => option.value === selectedOption.value)) {
      loadedOptions.push(selectedOption);
    }
    const extraOptions = field.options ? [] : (addedOptions[field.optionsKey ?? ''] ?? []);
    const fieldOptions = [
      ...loadedOptions,
      ...extraOptions.filter(
        (extra) => !loadedOptions.some((option) => option.value === extra.value),
      ),
    ];
    const addTable =
      !field.options && field.optionsKey ? OPTION_TABLES[field.optionsKey] : undefined;
    const addButton = (onAdded: (value: string) => void) =>
      addTable ? (
        <QuickAddButton
          table={addTable}
          onCreated={(option) => {
            const key = field.optionsKey as string;
            setAddedOptions((current) => ({
              ...current,
              [key]: [...(current[key] ?? []), { value: option.value, label: option.label }],
            }));
            onAdded(option.value);
          }}
        />
      ) : null;

    const control = (() => {
      switch (field.type) {
        case 'textarea':
        case 'geography':
          return (
            <textarea
              className="input"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value)}
              placeholder={field.placeholder}
              rows={field.type === 'geography' ? 5 : 3}
              value={(value as string) ?? ''}
            />
          );
        case 'number':
          return (
            <input
              className="input"
              id={field.name}
              max={field.max}
              min={field.min}
              onChange={(event) => setValue(field.name, event.target.value)}
              placeholder={field.placeholder}
              required={field.required}
              step={field.step ?? 1}
              type="number"
              value={value === null || value === undefined ? '' : String(value)}
            />
          );
        case 'datetime':
        case 'date':
          return (
            <input
              className="input"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value)}
              required={field.required}
              type={field.type === 'datetime' ? 'datetime-local' : 'date'}
              step={field.type === 'datetime' ? 'any' : undefined}
              value={(value as string) ?? ''}
            />
          );
        case 'checkbox':
          return (
            <label className="inline" htmlFor={field.name}>
              <input
                checked={value === true}
                id={field.name}
                onChange={(event) => setValue(field.name, event.target.checked)}
                type="checkbox"
              />
              <span className="small">{field.label}</span>
            </label>
          );
        case 'select': {
          const select = (
            <select
              className="input"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value || null)}
              required={field.required}
              value={(value as string) ?? ''}
            >
              {/* A required select starts on a placeholder: without it the browser shows the
                  first option as chosen while the value is still empty, and saving then
                  says the field is required (e.g. a list with one country). */}
              {field.required ? (
                <option disabled value="">
                  Choose {field.label.toLowerCase()}…
                </option>
              ) : (
                <option value="">{emptyLabel(field)}</option>
              )}
              {fieldOptions.map((option) => (
                <option key={option.value} value={option.value}>
                  {option.secondary ? `${option.label} — ${option.secondary}` : option.label}
                </option>
              ))}
            </select>
          );
          if (!addTable) return select;
          return (
            <span className="select-with-add">
              {select}
              {addButton((added) => setValue(field.name, added))}
            </span>
          );
        }
        case 'multi-select':
          return (
            <div className="multi-select" id={field.name}>
              {addTable ? (
                <span className="inline" style={{ justifyContent: 'flex-end' }}>
                  {addButton((added) => {
                    const current = Array.isArray(value) ? (value as string[]) : [];
                    setValue(field.name, [...current.filter((item) => item !== added), added]);
                  })}
                </span>
              ) : null}
              {fieldOptions.length === 0 ? (
                <span className="small muted">
                  {filter && !values[filter.field]
                    ? `Choose the ${(fields.find((f) => f.name === filter.field)?.label ?? filter.field).toLowerCase()} first.`
                    : 'No options available.'}
                </span>
              ) : (
                fieldOptions.map((option) => {
                  const selected = Array.isArray(value)
                    ? (value as string[]).includes(option.value)
                    : false;
                  return (
                    <label className="inline" key={option.value}>
                      <input
                        checked={selected}
                        onChange={(event) => {
                          const current = Array.isArray(value) ? [...(value as string[])] : [];
                          const next = event.target.checked
                            ? [...current, option.value]
                            : current.filter((item) => item !== option.value);
                          setValue(field.name, next);
                        }}
                        type="checkbox"
                      />
                      <span className="small">
                        {option.secondary ? `${option.label} (${option.secondary})` : option.label}
                      </span>
                    </label>
                  );
                })
              )}
            </div>
          );
        case 'tags':
          return (
            <input
              className="input"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value)}
              placeholder="comma, separated, names"
              value={
                Array.isArray(value) ? (value as string[]).join(', ') : ((value as string) ?? '')
              }
            />
          );
        case 'json':
          return (
            <textarea
              className="input mono"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value)}
              placeholder={field.placeholder}
              rows={4}
              value={(value as string) ?? ''}
            />
          );
        case 'profile': {
          const chosen =
            (values.profile_label as string | undefined) ?? (value ? String(value) : undefined);
          return (
            <div className="profile-search">
              <input
                className="input"
                id={field.name}
                onChange={(event) => {
                  setProfileQuery(event.target.value);
                  setProfileHits([]);
                  setValue(field.name, null);
                  setValue('profile_label', null);
                }}
                placeholder="Search by name, phone or email"
                value={profileQuery}
              />
              {chosen && chosen !== profileQuery ? (
                <div className="small muted">Selected: {chosen}</div>
              ) : null}
              {profileHits.length > 0 ? (
                <div className="profile-hits">
                  {profileHits.map((hit) => (
                    <button
                      className="profile-hit"
                      key={hit.id}
                      onClick={() => {
                        setValue(field.name, hit.id);
                        setValue(
                          'profile_label',
                          `${hit.name}${hit.email ? ` (${hit.email})` : ''}`,
                        );
                        setProfileQuery(hit.name);
                        setProfileHits([]);
                      }}
                      type="button"
                    >
                      <span>{hit.name}</span>
                      <span className="small muted">{hit.email}</span>
                    </button>
                  ))}
                </div>
              ) : null}
            </div>
          );
        }
        case 'file': {
          const upload = field.upload;
          const path = String(value ?? '');
          const previewUrl = upload
            ? ((values[`${field.name}__url`] as string | undefined) ??
              publicIconUrl(upload.bucket, path))
            : null;
          return (
            <div className="file-upload">
              {previewUrl ? (
                <div className="file-preview">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img alt="" src={previewUrl} />
                </div>
              ) : null}
              <input
                accept={upload?.accept}
                className="input"
                disabled={uploadingField === field.name}
                id={field.name}
                onChange={(event) => void handleFile(field, event.target.files?.[0] ?? null)}
                type="file"
              />
              <div className="small muted">
                {uploadingField === field.name ? (
                  'Uploading…'
                ) : path ? (
                  <>
                    Current file: <span className="mono">{path}</span>
                  </>
                ) : (
                  'No file chosen.'
                )}
              </div>
            </div>
          );
        }
        case 'text':
        default:
          return (
            <input
              className="input"
              id={field.name}
              onChange={(event) => setValue(field.name, event.target.value)}
              placeholder={field.placeholder}
              required={field.required}
              value={(value as string) ?? ''}
            />
          );
      }
    })();

    const isCheckbox = field.type === 'checkbox';

    return (
      <div className={`field${isCheckbox ? ' field-check' : ''}`} key={field.name}>
        {!isCheckbox ? <label htmlFor={field.name}>{field.label}</label> : null}
        {control}
        {field.help ? <div className="small muted">{field.help}</div> : null}
        {field.name === 'reference_codes' && cityPreviewing ? (
          <div className="small muted">Building the city boundary from the selected districts…</div>
        ) : null}
        {error ? <div className="field-error">{error}</div> : null}
      </div>
    );
  };

  return (
    <div
      aria-modal="true"
      className="dialog-backdrop"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && !submitting) onClose();
      }}
      role="dialog"
    >
      <div className={`dialog${preview ? ' dialog-wide' : ''}`}>
        <div className="dialog-head">
          <div>
            <h2 className="dialog-title">{title}</h2>
            {description ? <p className="small muted">{description}</p> : null}
          </div>
          <button
            aria-label="Close"
            className="btn btn-sm"
            disabled={submitting}
            onClick={onClose}
            type="button"
          >
            ✕
          </button>
        </div>

        <form noValidate onSubmit={handleSubmit}>
          <div className="dialog-body">
            {serverError ? <div className="notice notice-error">{serverError}</div> : null}
            <div className="form-grid">{visibleFields.map(renderField)}</div>
            {preview ? (
              <TemplatePreview
                body={(values[preview.bodyField] as string) ?? ''}
                title={(values[preview.titleField] as string) ?? ''}
                variables={
                  preview.variablesField
                    ? ((values[preview.variablesField] as string[]) ?? [])
                    : undefined
                }
              />
            ) : null}
          </div>
          <div className="dialog-foot">
            <button className="btn" disabled={submitting} onClick={onClose} type="button">
              Cancel
            </button>
            <button className="btn btn-primary" disabled={submitting} type="submit">
              {submitting ? 'Saving…' : 'Save'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
