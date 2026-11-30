# Make the SafeShift admin console easier to use

Build the first release around two tasks. A safety worker should be able to read an urgent alert and mark it as seen without leaving Home. A support agent should be able to open a waiting customer's conversation from Home and reply. Put reports and setup tools in a short menu.

## What gets in the way today

I checked the dashboard locally with sample data for a full-access user, a user who can only view tickets, and a fleet owner. I also tried a failed data request and traced the task pages in the code. Staff testing is still needed to measure time and check the wording.

- **The menu can fill a phone screen several times.** Full access shows **54 links** in the side menu, including 30 setup links. Setup pages repeat those destinations in a second menu. At 820 pixels wide or less, staff must scroll past the menus to reach the form. [Main menu](apps/admin-console/components/shell.tsx) · [Setup menu](apps/admin-console/components/configuration/configuration-nav.tsx) · [Screen layout](apps/admin-console/app/globals.css)
- **Home can send people in circles.** Eight number cards appear before the work lists. None links to the work it counts. The ticket-only account saw **Open safety desk** and **Review queue**. Either link sends that account back to Home. [Dashboard](<apps/admin-console/app/(console)/dashboard/page.tsx>) · [Page access checks](apps/admin-console/lib/guard.ts)
- **An alert can be easy to miss.** When the data request failed, Home showed **0** and **No open safety alerts.** The **Open SOS** count also includes routine safety checks. The list shows the five newest open or acknowledged alerts, so an older emergency can drop out of view. [Dashboard](<apps/admin-console/app/(console)/dashboard/page.tsx>) · [How alerts are counted](supabase/migrations/0126_phase_9_admin_console_support.sql) · [Alert types](supabase/migrations/0125_phase_9_safety_trip_sharing.sql)
- **Common actions are hard to find.** Staff must open a three-dot menu to acknowledge an alert or restart a driver search. People with record access can also see general edit or delete options in these menus. [Safety alerts](<apps/admin-console/app/(console)/incidents/page.tsx>) · [Stuck jobs](<apps/admin-console/app/(console)/jobs/stuck/page.tsx>) · [Row actions](apps/admin-console/components/record-actions.tsx)
- **A private note looks like a customer reply.** The Tickets page offers seven queue and status links plus a browse and export link. Inside a ticket, the same **Send reply** button can send a customer message or save a private note. One checkbox decides who can read it. [Tickets](<apps/admin-console/app/(console)/support/page.tsx>) · [Reply form](<apps/admin-console/app/(console)/support/[id]/page.tsx>)

## Give each team a useful Home screen

Use **Home**, up to **two work links**, and **All tools** as the main menu. Keep the links in the same order and mark the current page. On Home, show a short list called **Needs attention**. Each item names the person or job, when it needs attention, and what staff can do. The table gives starting choices to test. [W3C guidance on consistent navigation](https://www.w3.org/WAI/WCAG22/Understanding/consistent-navigation.html)

| Staff member                   | Work links                     | What appears first on Home                                                                                                                |
| ------------------------------ | ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------- |
| Safety or document reviewer    | Safety alerts, Document checks | Unseen emergencies first. A reviewer can open a named driver's documents directly.                                                        |
| Dispatcher                     | Jobs, Drivers                  | **Jobs that need help** opens the existing list of stuck jobs. Each row gives the reason and the next action.                             |
| Support agent                  | Tickets, People                | Tickets waiting for this agent's reply, earliest deadline first. Open the ticket by its subject. Give unassigned tickets a separate link. |
| Finance worker                 | Payments, Payouts              | A refund waiting for payment confirmation opens the original charge with that refund in view.                                             |
| Staff who manage vehicle types | Vehicle types, Settings        | Select a vehicle type by name. Show its country or “All countries” beside it.                                                             |

Show people only the links they can open and the actions they can take. Check that access on the server for each list, count and change. For staff with several duties, put urgent alerts first if they handle safety. For a fleet owner, make **My fleet** their Home, showing their own vehicles and drivers. [Existing permission rules](apps/admin-console/lib/areas.ts) · [Fleet screen](<apps/admin-console/app/(console)/fleets/page.tsx>)

**All tools** opens one searchable list. Group links under **Jobs and people**, **Safety and support**, **Money**, **Reports**, and **Settings**. Each result opens its page directly. Move weekly totals to Reports and recent staff activity to **Change history**. Replace the repeated setup menus with this list. The current Settings address should open it with Settings selected. A search for “support categories” should lead to one editor. Keep existing bookmarks working. [Guidance on showing rarely used tools](https://www.nngroup.com/articles/progressive-disclosure/) · [Current Settings page](<apps/admin-console/app/(console)/settings/page.tsx>) · [Current setup entry](<apps/admin-console/app/(console)/settings/configuration/page.tsx>)

On a phone, put the page title and **All tools** at the top, with urgent work directly below. One tap on **All tools** opens the list with the person's work links first. Keep the row's main action in view at a width of 320 pixels. Test with a keyboard and at high zoom. [W3C guidance on narrow screens](https://www.w3.org/WAI/WCAG22/Understanding/reflow.html)

## Shorten the paths staff use

Start each example on the signed-in desktop dashboard with a matching item in the list. Count each link, button, menu choice and confirmation once. Reading, typing, scrolling and focusing a field are outside these counts. The right column gives design targets.

| Task                                               | Path today                                               | Proposed path                                                                                         |
| -------------------------------------------------- | -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| Mark an open SOS alert as seen                     | **3** · Open safety desk → row menu → Acknowledge        | **1** · Mark as seen on the alert on Home                                                             |
| Restart the driver search for a stuck job          | **4** · Jobs → Stuck jobs → row menu → Search again      | **2** · Jobs that need help → Search for a driver on the job                                          |
| Find an overdue ticket and reply to the customer   | **4** · Support → Overdue → ticket number → Send reply   | **2** · Open the overdue ticket on Home → Send reply                                                  |
| Open a pending driver's uploaded images for review | **2** · Review queue → driver ID                         | **1** · Review documents beside the driver's name on Home                                             |
| Record a waiting refund as paid after a transfer   | **4** · Payments → refund row menu → Resolve → Mark paid | **2** · Open the waiting refund on Home → enter the transfer reference and select Mark refund as paid |
| Rename a vehicle type                              | **4** · Vehicle Types → row menu → Edit → Save           | **3** · Vehicle types → select the named type to edit → Save changes                                  |

Link to the current document preview, conversation, refund form or settings editor. After a save, show the result where the person acted. Keep their filters and place in the list. Put general data edits and deletes in **All tools → Data records** for staff with access. [Driver documents](<apps/admin-console/app/(console)/drivers/[id]/page.tsx>) · [Payments list](<apps/admin-console/app/(console)/payments/page.tsx>) · [Refund form](<apps/admin-console/app/(console)/payments/[id]/page.tsx>) · [Settings table](apps/admin-console/components/configuration/configuration-table.tsx)

- **Safety alerts.** Show the alert type, job reference, time and report beside **Mark as seen**. After saving, show “Seen by you. This alert is still active.” If a colleague got there first, show who saw it. Ask staff to confirm **Resolve alert**. Count only open SOS reports under **Open SOS** and link to those reports. In the short list, put unseen emergencies first before choosing five alerts to show. Show “No open safety alerts” only after a successful load. On failure, show “We could not load the alerts” with **Try again**.
- **Tickets.** Put **My tickets** first. Put other statuses in one **Filter** control and exports under **More actions**. In the conversation, show the audience above the message box. **Reply to customer** ends with **Send reply**. **Staff note** shows “Only staff can read this” and ends with **Save note**. Keep the draft if sending fails.
- **Documents and money.** Show the driver and their documents together before a decision. Staff who reject a request must give a reason the applicant can read. For a new refund, show the customer, amount and currency before staff confirm. Marking an existing refund as paid still needs its transfer reference. Keep a record of who acted. [Verification decisions](<apps/admin-console/app/(console)/verifications/page.tsx>) · [Refund actions](<apps/admin-console/app/(console)/payments/actions.ts>)

## Use words staff can act on

Use one name for each task wherever it appears. Start buttons with a verb and give each form one main button. Choose familiar words and short sentences that translate clearly. Ask staff to explain the labels in their own words. [UK Home Office guidance for readers who use English as a second language](https://hodigital.blog.gov.uk/2015/12/29/tips-for-writing-for-non-native-english-speakers/) · [GOV.UK button guidance](https://design-system.service.gov.uk/components/button/)

| Current text                              | Suggested text                                                          |
| ----------------------------------------- | ----------------------------------------------------------------------- |
| Needs on-call acknowledgement             | New alert                                                               |
| GBV · 7d                                  | Total booking value in the last 7 days                                  |
| Waiting customer                          | Waiting for the customer                                                |
| Response due (UTC)                        | Reply by 25 Nov at 14:00 (East Africa Time)                             |
| Rejection reason (shown to the applicant) | Why are you rejecting this request? The applicant will see your answer. |
| Rate (fraction)                           | Tax rate (%). Enter 18 for 18%.                                         |

Show deadlines in the staff member's time zone and name it. For tax, save 18% as 0.18 and show 18 when editing it again. If an answer is missing, say how to fix it beside the field. Keep the other answers. For example, “Enter the transfer reference from your payment receipt.” [Current tax form](apps/admin-console/lib/configuration/resources/policies.ts) · [GOV.UK guidance on form errors](https://design-system.service.gov.uk/components/error-summary/)

## Build and test in this order

1. **Start with safety and support.** Ask staff in each team to do their usual work on the current screen using sample cases. Record their first click, time, wrong turns, and whether they finish without help. Use their most common tasks to choose the two work links.
2. **Build the menu and the first two tasks.** Fix the alert count and failed-load message first. Connect the alert button to the existing save action and return the result to Home. Connect ticket subjects to their conversations. Try an older SOS behind five newer routine alerts, a failed load, an empty list, a private note, and a ticket-only account on both phone and desktop. [Alert and ticket actions](apps/admin-console/app/actions/admin.ts)
3. **Extend what works.** Apply the same row actions to jobs, documents, refunds and settings. Check saved links, required reasons and confirmations. Use **Tab**, **Enter** and **Escape** to finish a task, close a menu and return to the same row.

For the first trial, aim for five people per pilot team, including staff who use English as a second language. Give them a goal in their own work terms, such as “Tell your colleague about this ticket privately.” Use different sample cases on the old and new screens. Let staff try without coaching. [GOV.UK guidance on testing with users](https://www.gov.uk/service-manual/user-research/using-moderated-usability-testing)

**Suggested targets for release.** For each routine task, aim for four of five staff to finish without help. At least three should meet the click target and finish faster than on the old screen. Every support tester should know who will read their message. Every safety tester should know that a seen alert still needs follow-up. If anyone closes the wrong alert or sends a private note to a customer, change that screen and test it again.
