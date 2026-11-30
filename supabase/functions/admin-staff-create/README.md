# admin-staff-create

Adds a staff member to the admin console: a sign-in account, a staff profile and one role grant.

- **Auth:** `manage_admins` permission. Only a caller with a live `super_admin` grant may create
  another `super_admin`.
- **Method:** `POST`.
- **Body:** `{ email, full_name, role_name, phone?, country_id?, city_id?, expires_at? }`. `phone`
  uses the international format (`+255712345678`). `city_id` needs `country_id`, and the city must
  be in that country. `expires_at` is an ISO time in the future.
- **Response:** `201` with
  `{ profile_id, email, full_name, role_name, role_label, temporary_password }`.

The account gets a random 16-character temporary password and `must_change_password: true` in its
user metadata. The console shows the password to the admin once and asks the new person to choose
their own password at their first sign-in. The password is never stored or logged here.

An email that already has a profile is refused with `409 conflict`. Grant that person a role on the
Admin roles page instead, so nobody's existing password is replaced.

If writing the profile, the role grant or the `admin_actions_log` entry fails, the sign-in account
is deleted again, so the email can be used for a new attempt.
