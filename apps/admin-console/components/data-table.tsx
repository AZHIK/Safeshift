import type { ReactNode } from 'react';

export function DataTable({
  columns,
  rows,
  actions,
  empty = 'No records found.',
  rowIds,
  selectedId,
}: {
  columns: string[];
  rows: ReactNode[][];
  /**
   * The row's main action and its ⋮ menu, in a final column that stays in
   * view when the table scrolls sideways on a narrow screen.
   */
  actions?: ReactNode[];
  empty?: string;
  /** An id for each row, so a link or a redirect can land on it (#id). */
  rowIds?: (string | undefined)[];
  /** The row to highlight, e.g. the one the person just acted on. */
  selectedId?: string;
}) {
  if (rows.length === 0) {
    return <div className="table-empty">{empty}</div>;
  }
  return (
    <div className="table-wrap">
      <table>
        <thead>
          <tr>
            {columns.map((column) => (
              <th key={column}>{column}</th>
            ))}
            {actions ? (
              <th className="col-actions">
                <span className="sr-only">Actions</span>
              </th>
            ) : null}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, index) => (
            <tr
              className={
                rowIds?.[index] && rowIds[index] === selectedId ? 'row-selected' : undefined
              }
              id={rowIds?.[index]}
              key={index}
              tabIndex={rowIds?.[index] ? -1 : undefined}
            >
              {row.map((cell, cellIndex) => (
                <td key={cellIndex}>{cell}</td>
              ))}
              {actions ? <td className="col-actions">{actions[index] ?? null}</td> : null}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
