import { Suspense } from 'react';

import { FlashToast } from '@/components/flash-toast';
import { ListMemory } from '@/components/list-memory';
import { Shell } from '@/components/shell';

/** Every console page belongs to a signed-in user: never prerender one at build. */
export const dynamic = 'force-dynamic';

/**
 * `modal` is a parallel route: add and edit pages opened from a list are
 * shown there, over the list, as a dialog (see app/(console)/@modal).
 *
 * Nothing here waits for Supabase: the frame is sent straight away and the
 * Shell streams in the menu and the page once the session has loaded. The
 * Shell also refuses the page to anyone without an active console role.
 */
export default function ConsoleLayout({
  children,
  modal,
}: {
  children: React.ReactNode;
  modal: React.ReactNode;
}) {
  return (
    <Shell>
      {children}
      {modal}
      <Suspense fallback={null}>
        <ListMemory />
        <FlashToast />
      </Suspense>
    </Shell>
  );
}
