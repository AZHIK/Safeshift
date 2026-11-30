import { RouteModal } from '@/components/modal';
import Page from '@/app/(console)/data/[table]/[key]/edit/page';

export const dynamic = 'force-dynamic';

/** Edit record, opened from a list: shown as a dialog over that list. */
export default function ModalPage(props: Parameters<typeof Page>[0]) {
  return (
    <RouteModal title="Edit record">
      <Page {...props} />
    </RouteModal>
  );
}
