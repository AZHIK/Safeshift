import { describe, expect, it, vi } from 'vitest';

vi.mock('@/app/(console)/fleet/actions', () => ({ addDocumentAction: vi.fn() }));
vi.mock('@/lib/supabase/client', () => ({ getBrowserClient: vi.fn() }));

const { collectDocuments } = await import('@/app/(console)/fleet/document-fields');

const licence = {
  id: 'l',
  code: 'driving_licence',
  name: 'Driving licence',
  is_required: true,
  has_expiry: true,
};
const insurance = {
  id: 'i',
  code: 'insurance_certificate',
  name: 'Insurance certificate',
  is_required: true,
  has_expiry: true,
};
const police = {
  id: 'p',
  code: 'police_clearance',
  name: 'Police clearance',
  is_required: false,
  has_expiry: true,
};

const file = (name = 'a.pdf', type = 'application/pdf') => new File(['x'], name, { type });
const form = (values: Record<string, string | File>) => {
  const data = new FormData();
  Object.entries(values).forEach(([k, v]) => data.set(k, v));
  return data;
};
const future = '2099-01-01';

describe('document fields (the same standard as the driver app)', () => {
  it('needs every required document complete', () => {
    const { errors } = collectDocuments(form({}), [licence, insurance]);
    expect(errors).toEqual([
      'Driving licence: choose the file.',
      'Insurance certificate: choose the file.',
    ]);
  });

  it('needs the number, the expiry of a type that expires, and the insurance company', () => {
    const { errors } = collectDocuments(form({ doc_i_file: file() }), [insurance]);
    expect(errors).toEqual([
      'Insurance certificate: enter the document number.',
      'Insurance certificate: enter the expiry date.',
      'Insurance certificate: enter the insurance company.',
    ]);
  });

  it('takes a complete document, and skips an optional one left empty', () => {
    const { entries, errors } = collectDocuments(
      form({ doc_l_file: file(), doc_l_number: ' DL-1 ', doc_l_expires: future }),
      [licence, police],
    );
    expect(errors).toEqual([]);
    expect(entries.map((e) => [e.requirement.code, e.number, e.expiresAt])).toEqual([
      ['driving_licence', 'DL-1', future],
    ]);
  });

  it('refuses expired documents and files that are not photos or PDFs', () => {
    const { errors } = collectDocuments(
      form({
        doc_l_file: file('a.exe', 'application/x-msdownload'),
        doc_l_number: '1',
        doc_l_expires: '2001-01-01',
      }),
      [licence],
    );
    expect(errors).toEqual([
      'Driving licence: upload a photo (JPG, PNG, WebP) or a PDF.',
      'Driving licence: this document has expired.',
    ]);
  });
});
