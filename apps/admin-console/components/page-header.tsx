import type { ReactNode } from 'react';

import { RowMenu } from './row-menu';

export function PageHeader({
  title,
  description,
  actions,
  records,
}: {
  title: string;
  description?: string;
  actions?: ReactNode;
  /** Record sets this page can browse and export, offered under More actions. */
  records?: string[];
}) {
  return (
    <div className="page-head">
      <div>
        <h1 className="page-title">{title}</h1>
        {description ? <p className="page-desc">{description}</p> : null}
      </div>
      {actions || records?.length ? (
        <div className="page-actions">
          {actions}
          {records?.length ? (
            <RowMenu
              label="More actions"
              text="More actions"
              items={records.map((key) => ({
                kind: 'link' as const,
                label: `Browse and export ${key.replaceAll('-', ' ')}`,
                href: `/records/${key}`,
              }))}
            />
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
