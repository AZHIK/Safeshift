import { RouteModal } from '@/components/modal';
import Page from '@/app/(console)/catalog/cargo-types/[id]/page';

export const dynamic = 'force-dynamic';

/** Edit cargo type, opened from a list: shown as a dialog over that list. */
export default function ModalPage(props: Parameters<typeof Page>[0]) {
  return (
    <RouteModal title="Edit cargo type" wide>
      <Page {...props} />
    </RouteModal>
  );
}
