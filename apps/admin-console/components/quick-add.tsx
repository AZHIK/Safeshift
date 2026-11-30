import { AddOptionButton } from '@/components/quick-create';
import { canQuickCreate } from '@/lib/data-records';

/**
 * Server side of the "+" beside a plain <select>: shown only when the
 * caller may add rows to the table the select picks from.
 */
export async function QuickAdd({ table, selectId }: { table: string; selectId: string }) {
  return (await canQuickCreate(table)) ? (
    <AddOptionButton selectId={selectId} table={table} />
  ) : null;
}
