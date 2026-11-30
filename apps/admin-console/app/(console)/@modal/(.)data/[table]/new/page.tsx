import { RouteModal } from '@/components/modal';
import Page from '@/app/(console)/data/[table]/new/page';

export const dynamic = 'force-dynamic';

/** Add record, opened from a list: shown as a dialog over that list. */
export default function ModalPage(props: Parameters<typeof Page>[0]) {
  return (
    <RouteModal title="Add record">
      <Page {...props} />
    </RouteModal>
  );
}
