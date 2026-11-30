import { RouteModal } from '@/components/modal';
import Page from '@/app/(console)/promos/new/page';

export const dynamic = 'force-dynamic';

/** New promo, opened from the promo list: shown as a dialog over that list. */
export default function ModalPage() {
  return (
    <RouteModal title="New promo" wide>
      <Page />
    </RouteModal>
  );
}
