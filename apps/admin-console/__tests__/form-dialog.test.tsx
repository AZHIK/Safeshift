import { act, fireEvent, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { beforeEach, describe, expect, it, vi } from 'vitest';

let search = new URLSearchParams();
vi.mock('next/navigation', () => ({
  useSearchParams: () => search,
  useRouter: () => ({ back: vi.fn(), push: vi.fn(), refresh: vi.fn() }),
}));

import { FormDialog } from '@/components/modal';

/** The page's form, as the server renders it. A new element = a new render. */
const pageForm = (version: number) => (
  <form data-version={version} onSubmit={(event) => event.preventDefault()}>
    <label>
      Name
      <input name="name" />
    </label>
    <button type="submit">Save</button>
  </form>
);

function Page({ version }: { version: number }) {
  return (
    <>
      <button type="button">Elsewhere</button>
      <FormDialog title="Add a thing" trigger="Add thing">
        {pageForm(version)}
      </FormDialog>
    </>
  );
}

describe('FormDialog', () => {
  beforeEach(() => {
    search = new URLSearchParams();
  });

  it('opens as a labelled modal with focus in the first field, and Escape returns focus', async () => {
    render(<Page version={1} />);
    const trigger = screen.getByRole('button', { name: 'Add thing' });
    await userEvent.click(trigger);
    const dialog = screen.getByRole('dialog', { name: 'Add a thing' });
    expect(dialog).toHaveAttribute('aria-modal', 'true');
    expect(screen.getByLabelText('Name')).toHaveFocus();
    await userEvent.keyboard('{Escape}');
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    expect(trigger).toHaveFocus();
  });

  it('keeps Tab inside the dialog', async () => {
    render(<Page version={1} />);
    await userEvent.click(screen.getByRole('button', { name: 'Add thing' }));
    for (let i = 0; i < 5; i++) await userEvent.tab();
    expect(screen.getByRole('dialog')).toContainElement(document.activeElement as HTMLElement);
  });

  it('closes when the server answers a save without an error', async () => {
    const { rerender } = render(<Page version={1} />);
    await userEvent.click(screen.getByRole('button', { name: 'Add thing' }));
    fireEvent.submit(screen.getByRole('button', { name: 'Save' }).closest('form')!);
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    search = new URLSearchParams('ok=Saved');
    act(() => rerender(<Page version={2} />));
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
  });

  it('stays open with the message when the save fails', async () => {
    const { rerender } = render(<Page version={1} />);
    await userEvent.click(screen.getByRole('button', { name: 'Add thing' }));
    await userEvent.type(screen.getByLabelText('Name'), 'Typed answer');
    fireEvent.submit(screen.getByRole('button', { name: 'Save' }).closest('form')!);
    search = new URLSearchParams('error=A name is required');
    act(() => rerender(<Page version={2} />));
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    expect(screen.getByRole('alert')).toHaveTextContent('A name is required');
    expect(screen.getByLabelText('Name')).toHaveValue('Typed answer');
  });
});
