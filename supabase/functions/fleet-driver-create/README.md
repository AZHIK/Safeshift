# fleet-driver-create

Adds a new driver to a fleet from the console's fleet **Drivers** page.

- **Auth:** a signed-in user who may manage the fleet's drivers — its owner with
  `manage_fleet_drivers`, or staff whose `manage_fleets` covers the fleet. Checked by
  `fleet_can_manage(fleet, 'drivers')` (migration 0190), called as the caller.
- **Method:** `POST`.
- **Body:** `{ fleet_id, full_name, phone, licence_number, licence_expiry, email?, home_city_id? }`.
  `phone` uses the international format (`+255712345678`); `licence_expiry` is `YYYY-MM-DD`.
- **Response:** `201` with `{ driver_id, full_name, phone }`.

The driver gets a sign-in account for the phone (no password: they sign in to the driver app with an
SMS code), a `driver` profile and a driver record awaiting verification, and an active fleet
membership. The console then uploads every document the catalogue requires (migration 0192), each
with its number and expiry, which opens a verification request. SafeShift cannot approve the driver
until all required documents are on file — the same rule as for drivers who sign up in the driver
app.

A phone or email that already has an account is refused with `409 conflict`: an existing SafeShift
driver is never attached to a fleet without their consent. If the profile, driver record or
membership cannot be written, the account is deleted again.
