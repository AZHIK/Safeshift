'use client';

/**
 * The submit button of the refund form. Before anything is sent it asks the
 * person to confirm the customer, the amount and the currency they entered.
 */
export function RefundSubmit({ customer, currency }: { customer: string; currency: string }) {
  return (
    <button
      className="btn btn-primary"
      onClick={(event) => {
        const form = event.currentTarget.form;
        const amount = Number(
          form?.querySelector<HTMLInputElement>('input[name="amount"]')?.value ?? 0,
        );
        const shown = new Intl.NumberFormat('en-TZ', { maximumFractionDigits: 2 }).format(amount);
        if (
          !window.confirm(
            `Refund ${currency} ${shown} to ${customer}?\n\nThe money is sent to the customer and cannot be taken back here.`,
          )
        ) {
          event.preventDefault();
        }
      }}
      type="submit"
    >
      Send refund
    </button>
  );
}
