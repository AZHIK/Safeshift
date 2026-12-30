# Design 0018 — Fleet owners run their fleet in the admin console

> **No tax in this phase** (migration 0232): VAT and withholding are held at zero, and `tax_rates`,
> its functions and `manage_taxes` are gone. The tax parts below describe the original design.

- **Status:** implemented 2026-11-30 (migrations 0189–0191, Edge Functions `fleet-driver-create`,
  `admin-fleet-create`, updated `payout-execute`; console pages under `/fleet`).
- **Decisions (product owner, 2026-11-30):**
  1. No separate app for fleet owners; everything is in the admin console.
  2. **The driver's share of a fleet job is paid to the fleet**, not to the driver. The owner pays
     their drivers.
  3. Owners **create new driver accounts** (name and phone). A person already on SafeShift is never
     attached to a fleet from the console; support moves them, with their consent.

## What an owner does

| Page                                      | Operations                                                                                                                                                    |
| ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/fleet`                                  | Fleet status, counts, this month's earnings, and a to-do list (unverified drivers or vehicles, unassigned pairs, missing payout account).                     |
| `/fleet/drivers`, `/fleet/drivers/[id]`   | Add a driver (new account, signs in to the driver app by SMS code), upload their documents for verification, give them a vehicle, remove them from the fleet. |
| `/fleet/vehicles`, `/fleet/vehicles/[id]` | Add a vehicle owned by the fleet, upload its documents, assign or unassign a driver, retire or return it to service.                                          |
| `/fleet/jobs`                             | Jobs in progress (refreshing every 30 s, with the driver's last position), completed, cancelled, by period.                                                   |
| `/fleet/earnings`                         | Fares, SafeShift commission, earnings per driver, payouts to the fleet; CSV statement.                                                                        |
| `/fleet/settings`                         | Trading name, TIN, contacts, main city, payout mobile-money number and provider.                                                                              |

Staff with `manage_fleets` (or `view_all_fleets`, read only) open the same pages for a fleet in their
territory with **Operations** on the Fleets list (`/fleet?fleet=<id>`).

## How it is built

- **Access** is decided in the database: every owner operation is a `security definer` function that
  calls `private.fleet_require(fleet, permission)` — the fleet's owner with the owner permission
  (`view_fleet`, `manage_fleet_drivers`, `manage_fleet_vehicles`, `manage_fleet_profile`,
  `view_fleet_earnings`), or staff whose `manage_fleets` scope covers the fleet. All need the second
  sign-in step (`aal2`). Owners never read the tables directly; personal data reads are access-logged.
- **Fleet jobs** are recorded when commission is charged: a trigger on `commission_ledger` writes the
  `fleet_billing_events` row for a fleet driver's job (the fleet at that moment). Before 0189 this table
  was only filled by seed data.
- **Fleet payouts:** `create_payout_batch` groups unpaid earnings by driver _and_ fleet. A fleet group
  becomes a payout with `payouts.fleet_id` set, sent to `fleets.payout_phone` (else the owner's phone)
  through `payout_destination_phone`, which `payout-execute` uses. The driver's own jobs are paid to
  the driver as before. Commission, withholding and the per-job payout items are unchanged.
- **Documents** are uploaded from the browser straight into the driver's or vehicle's storage folder
  (new storage rules allow the fleet's owner), then `fleet_add_document` records them, replaces the
  previous document of that type, and opens a verification request for SafeShift's checks team.

## One standard for every driver and vehicle (migration 0192)

A driver who signs up in the driver app and a driver added by a fleet owner give the same details and
documents; so do their vehicles. The standard is the document catalogue (`document_types`): every
active type for drivers (or vehicles) in the country that is marked required.

- `document_requirements(kind, country)` gives the list to both the driver app's sign-up and the
  console's Add driver / Add vehicle forms. Each document needs its file and number, an expiry date if
  the type expires, and the insurance company for an insurance certificate (`issuer`).
- The licence number and expiry on the driver record come from the driving-licence document in both
  paths. A typed make and model are matched to the catalogue.
- `admin_approve_verification` refuses a driver or vehicle with a required document missing, rejected
  or expired, and the Document checks page shows what is missing.
- Re-uploading a document in the app asks for the same details.

Drivers who signed up before this change gave four documents (ID, licence, vehicle registration,
insurance). If the catalogue requires more (it lists road service licence and vehicle inspection for
vehicles), their pending vehicles cannot be approved until those are added.

## Verification

`supabase/scripts/verify-fleet-owner-operations.sql` (rolled back) acts as a fleet owner: commission on
a fleet job is attributed to the fleet, the payout batch pays the fleet's account, the owner adds,
assigns, documents and retires a vehicle, uploads only into their own folders, removes a driver, reads
jobs, earnings and statements, and saves the payout account; another owner, and an owner without the
second sign-in step, are refused.

## Not covered yet

- Fleet owners self-registering (staff still add fleets).
- Inviting a driver already on SafeShift (needs the driver's consent in the driver app).
- One combined transfer per fleet and period: a fleet currently receives one transfer per driver.
