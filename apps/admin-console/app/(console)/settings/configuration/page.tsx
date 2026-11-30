import { redirect } from 'next/navigation';

export const dynamic = 'force-dynamic';

/** The old setup entry. Bookmarks open All tools with Settings selected. */
export default function ConfigurationIndexPage() {
  redirect('/tools?group=settings');
}
