import { redirect } from 'next/navigation';
import { Suspense } from 'react';

import { FlashToast } from '@/components/flash-toast';
import { ListMemory } from '@/components/list-memory';
import { Shell } from '@/components/shell';
import { getAdminSession } from '@/lib/auth';
import { getCallerPermissions } from '@/lib/configuration/guard';

/**
 * `modal` is a parallel route: add and edit pages opened from a list are
 * shown there, over the list, as a dialog (see app/(console)/@modal).
 */
export default async function ConsoleLayout({
  children,
  modal,
}: {
  children: React.ReactNode;
  modal: React.ReactNode;
}) {
  const session = await getAdminSession();
  if (!session) {
    redirect('/login?error=Your account has no active admin or fleet-owner role.');
  }

  const caller = await getCallerPermissions();

  return (
    <Shell permissions={[...caller.permissions]} session={session}>
      {children}
      {modal}
      <Suspense fallback={null}>
        <ListMemory />
        <FlashToast />
      </Suspense>
    </Shell>
  );
}
