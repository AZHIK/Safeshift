import Link from 'next/link';

/**
 * Said under a list that only loads its newest rows: when the limit is
 * reached, older rows exist, and the full list (paged, with export) has them.
 */
export function ListLimitNote({
  count,
  limit,
  records,
  noun,
}: {
  count: number;
  limit: number;
  /** Key of the full list under /records. */
  records: string;
  noun: string;
}) {
  if (count < limit) return null;
  return (
    <p className="small muted list-limit-note">
      Showing the latest {limit} {noun}.{' '}
      <Link href={`/records/${records}`}>Open the full list</Link> to page through older ones,
      filter by date or export.
    </p>
  );
}
