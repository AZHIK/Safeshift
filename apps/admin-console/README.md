# SafeShift Admin Console

Next.js 16 App Router console for operations, verification, support, finance,
fleet owners, and trust & safety.

## Environment (hosted Supabase)

The console reads `apps/admin-console/.env.local`. Do not edit that file by
hand. Put the hosted project's URL and anon key in
`supabase/functions/.env.local`, with `ENV=staging` or `ENV=prod`, then run
`pnpm creds:sync` from the repo root to regenerate it. For the full list of
variables, see
[Web app and admin console against a hosted Supabase project](../../README.md#web-app-and-admin-console-against-a-hosted-supabase-project).

## Local development

1. Start the local database: `npx supabase start`
2. Copy `.env.example` to `.env.local` and set the local anon key.
3. Run `pnpm --filter @safeshift/admin-console dev`.
4. Sign in with a seeded admin, for example `superadmin@safeshift.local` /
   `SafeshiftDev!2026`.

There is no self-registration. Staff with the `manage_admins` permission add
people under **All tools → Staff accounts → Add staff member**. That creates the
sign-in account, a staff profile and one role grant through the
`admin-staff-create` Edge Function, and shows a temporary password once. The new
person sets up their second sign-in step and then must choose their own password
at `/password` before any other page opens. Only a super admin can add another
super admin. To give an existing person a role, use **Admin roles** instead.

The Edge Function must be deployed to the Supabase project:

```bash
npx --yes supabase functions deploy admin-staff-create --project-ref <project-ref>
```

The first super admin is still created with `supabase/scripts/create-superuser.sh`. Fleet owners get the narrow
`fleet_owner` role and only see their own fleet.

The service-role key is never read by this app. Server components and actions
use the signed-in admin's session so RLS and permission checks remain in force.
