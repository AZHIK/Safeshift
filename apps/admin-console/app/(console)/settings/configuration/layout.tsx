import Link from 'next/link';

export const dynamic = 'force-dynamic';

/**
 * The frame of every setup page. The pages are listed in All tools, under
 * Settings, so there is no second menu here: one link leads back to that list.
 */
export default function ConfigurationLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="config-layout">
      <nav aria-label="Breadcrumb" className="breadcrumb">
        <Link href="/tools?group=settings">All tools · Settings</Link>
      </nav>
      <div className="config-content">{children}</div>
    </div>
  );
}
