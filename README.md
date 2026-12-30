# SafeShift

A digital logistics marketplace launching in Dar es Salaam, Tanzania — connecting
customers with verified drivers and trucks for moves, deliveries, and commercial
cargo.

Transparent pricing · Identity verification · Live GPS tracking · Digital proof
of delivery · Structured protection model.

Pilot: Stage 1 corridor, Dar es Salaam — 50–100 verified vehicles.

## Status

- **Database:** migrations, local demo seeds and SQL gates. CI runs every gate
  on each push; run them yourself with `pnpm db:verify`.
- **Customer and driver apps (Flutter):** phone OTP and Google sign-in, booking,
  live tracking, wallet, payments, documents, support, offline cache, push and
  deep links.
- **Admin console (Next.js):** operations, verification, pricing, payments,
  payouts, fleets, staff and settings.
- **Web app (Next.js):** a placeholder page only. There is no customer web
  booking or business portal yet.
- **Edge Functions:** implemented and tested with fake providers.

Not proven by this repository, because each needs real accounts or devices: a
hosted deployment, real SMS, push and mobile-money traffic, universal links
(the association files and the iOS entitlement are missing), and store builds.

## Stack

| Layer     | Technology                                                             |
| --------- | ---------------------------------------------------------------------- |
| Mobile    | Flutter: customer and driver apps                                      |
| Web       | Next.js App Router: admin console, web placeholder                     |
| Backend   | Supabase: Postgres/PostGIS, Auth, Storage, Realtime, Edge Functions    |
| Maps      | Google Maps Platform                                                   |
| Payments  | Snippe (mobile money in and out), cash. No cards, no automatic refunds |
| Messaging | Firebase Cloud Messaging, Meseji (SMS), Brevo (email)                  |
| Jobs      | Supabase `pg_cron`                                                     |
| CI        | GitHub Actions                                                         |

No error-reporting or uptime service is connected yet.

## Monorepo layout

```text
safeshift/
├── apps/
│   ├── customer-mobile/      # Flutter — Melos workspace
│   ├── driver-mobile/        # Flutter — Melos workspace
│   ├── admin-console/        # Next.js — pnpm workspace
│   └── web/                  # Next.js — pnpm workspace (placeholder)
├── packages/
│   ├── shared-flutter/       # Shared Dart tokens, formatters, models
│   └── shared-types/         # Shared TypeScript contracts + generated DB types
├── supabase/
│   ├── migrations/           # SQL migrations — source of truth
│   ├── scripts/              # Database and integration gates
│   ├── functions/            # Deno Edge Functions
│   └── seed*.sql             # Seed fixtures
├── docs/
│   ├── architecture/
│   ├── runbooks/
│   └── testing/
├── AppIcons/                 # Source icon pack
├── scripts/                  # Bootstrap and database verification
├── .github/workflows/        # CI
├── package.json              # pnpm + Turborepo entry point
├── pnpm-workspace.yaml
├── pubspec.yaml              # Dart pub workspace + Melos config
└── turbo.json
```

See `docs/architecture/0001-repository-structure.md` for the layout decision and
`docs/architecture/0014-monorepo-conventions.md` for tooling conventions.

## Prerequisites

- Node.js **24+** and Corepack
- pnpm **12.15.0** (pinned through `packageManager`)
- Flutter **3.47+** with Dart **3.13+**
- Melos **7.8.0** (pinned; newer Melos requires a `cli_util` version that
  conflicts with `flutter_launcher_icons` 0.14.4)
- Docker
- Supabase CLI — use `npx --yes supabase`, or install it globally

The repository currently pins:

```text
Node 24
pnpm 12.15.0
Flutter 3.47.1 / Dart 3.13.1
Melos 7.8.0
```

## Bootstrap

```bash
# from the repo root
corepack enable --install-directory "$HOME/.local/bin" pnpm
export PATH="$HOME/.local/bin:$PATH"
corepack pnpm run setup    # installs Node deps and bootstraps Melos
```

If `melos` is not on your PATH:

```bash
export PATH="$PATH:$HOME/.pub-cache/bin"
```

Manual equivalent:

```bash
corepack pnpm install
dart pub global activate melos 7.8.0
melos bootstrap
```

## Run the apps

```bash
# Next.js web
corepack pnpm dev:web

# Flutter apps, with every credential from supabase/functions/.env.local
pnpm mobile:customer
pnpm mobile:driver -- -d <device-id>

# Admin console (local Supabase stack)
corepack pnpm --filter @safeshift/admin-console dev
```

The web app runs at <http://localhost:3000>; the admin console runs at
<http://localhost:3001>.

## Database migrations and seed data

Run these commands from the repository root. Migrations in
`supabase/migrations/` create the database schema. Seed files are separate and
run in the order listed under `[db.seed].sql_paths` in `supabase/config.toml`.

### Local: migrate and seed

```bash
corepack pnpm db:start
corepack pnpm db:reset
corepack pnpm db:verify
```

`db:reset` **recreates the local database**, applies every migration, then
loads the ten files configured in `supabase/config.toml`. These include demo
users and jobs, shared configuration, the local SMS sandbox, and an inactive
example country. Use this command only when it is acceptable to discard local
database data.

### Local: migrations only, then seed separately

To recreate an empty local database with the schema but no application seed
rows:

```bash
corepack pnpm db:start
npx --yes supabase db reset --no-seed
```

When you are ready to load the local demo data, run the seed files in their
configured order:

```bash
(
for seed_file in \
  seed.sql seed-phase-2.sql seed-phase-3.sql seed-phase-4.sql \
  seed-phase-5.sql seed-phase-6.sql seed-phase-9.sql \
  seed-configuration.sql seed-local-sms.sql seed-example-country.sql; do
  psql -v ON_ERROR_STOP=1 \
    "postgresql://postgres:postgres@127.0.0.1:54322/postgres" \
    -f "supabase/$seed_file" || exit 1
done
)
```

`seed-configuration.sql` contains shared catalogue, permission, storage bucket,
Edge Function configuration, feature flag, and scheduled job rows. The other
files in the local seed list are for development; do not run them on a hosted
project.

### Hosted staging: migrations, then configuration seed

Use the project's ref (the part before `.supabase.co`), not its full hostname.
Link the intended staging project, preview pending migrations, then apply them
to that hosted project explicitly. An unqualified `db push` targets the local
stack with the current Supabase CLI. These commands do not load the local demo
seeds:

```bash
npx --yes supabase login
npx --yes supabase link --project-ref "<staging-project-ref>"
npx --yes supabase db push --dry-run --remote
npx --yes supabase db push --remote
```

Check that the dry run's `Target:` line names the intended hosted project
before running the push. If the checkout is already linked to that project,
skip the `link` command.

Then load staging configuration through `psql` using the staging database URL:

```bash
psql "$STAGING_DATABASE_URL" -v ON_ERROR_STOP=1 \
  -f supabase/seed-staging.sql
```

`seed-staging.sql` includes `seed-configuration.sql` and creates no demo users
or jobs. Set `STAGING_DATABASE_URL` to the staging project's Postgres connection
string before running it. Never use `db reset` against a hosted database; that
command removes its data.

`db:verify` runs every SQL gate in `supabase/scripts/` and stops at the first
failure. It leaves test rows behind, so run `db:reset` first when you repeat it.
The live integration gates run separately, against the local stack only (they
need the `supabase` CLI on your PATH, `jq` and `python3`):

```bash
supabase/scripts/verify-phase-8-integration.sh
supabase/scripts/verify-phase-9-functions.sh
supabase/scripts/verify-phase-9-integration.sh
```

If the `supabase` binary is not installed, the root scripts use `npx --yes
supabase`. To run the gates manually:

```bash
docker exec -i supabase_db_safeshift psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
  < supabase/scripts/verify-phase-6-schema.sql
```

## Hosted admin accounts

The admin console (`apps/admin-console`) signs in with **email + password** and
then calls `public.admin_console_role()`. That RPC only returns a role when
the profile has an active row in `public.admin_roles`, so a superuser needs
three pieces, not one:

| Piece                | Change                                               |
| -------------------- | ---------------------------------------------------- |
| `auth.users`         | email + password, email confirmed                    |
| `public.profiles`    | `primary_role = 'admin'`, `is_active = true`         |
| `public.admin_roles` | `role_name = 'super_admin'`, global scope, no expiry |

`supabase/scripts/create-superuser.sh` does all of that in one command, then
verifies the account can actually sign in and hold admin permissions.

### 1. Make sure the credentials are in place

The script reads `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` and
`SUPABASE_ANON_KEY` from the canonical credential file, so if that file is
already filled in there is nothing to export:

```bash
# supabase/functions/.env.local — server-only section
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_SERVICE_ROLE_KEY=<service-role-or-secret-key>
SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

If you would rather not put the key in a file, export it for the one command:

```bash
export SUPABASE_URL="https://<project-ref>.supabase.co"
export SUPABASE_SERVICE_ROLE_KEY="<service-role-or-secret-key>"
export SUPABASE_ANON_KEY="<anon-or-publishable-key>"
```

Get the service role key from the dashboard (**Project Settings → API
Keys → service_role**), or with:

```bash
npx --yes supabase projects api-keys --remote=<project-ref>
```

### 2. Inspect first

```bash
supabase/scripts/create-superuser.sh --email admin@safeshift.app --dry-run
```

This validates the key, checks the project is reachable, and reports what it
would change — without changing anything.

### 3. Create the superuser

```bash
supabase/scripts/create-superuser.sh \
  --email admin@safeshift.app \
  --password 'Use-A-Long-Password-2026!' \
  --name 'Platform Admin'
```

Omit `--password` and the script prompts for it (twice, without echo).

Expected output:

```text
==> Pre-flight checks
  ok Service role key accepted (role: service_role)
  ok Project reachable at https://<project-ref>.supabase.co
  ok 99 admin permissions in the catalogue
==> Creating the auth user
  ok Created auth user (…)
==> Promoting the profile to primary_role = 'admin'
  ok Profile updated (primary_role = admin, is_active = true)
==> Granting the 'super_admin' role
  ok Granted 'super_admin' (global scope, no expiry)
==> Verifying the account can sign in and hold permissions
  ok Signed in successfully
  ok admin_console_role() = super_admin
  ok current_user_role() = admin
  ok has_permission('view_all_users') = true
```

### 4. Sign in

Use the same email and password on the admin console at
`http://localhost:3001/login`. The console reads the Supabase URL and anon key
from `apps/admin-console/.env.local`, which `scripts/sync-dart-defines.sh`
generates from the canonical file.

### Options

| Flag              | Effect                                                                 |
| ----------------- | ---------------------------------------------------------------------- |
| `--dry-run`       | Validate the credentials and report what would change.                 |
| `--role <name>`   | Grant a different `admin_roles.role_name` (default `super_admin`).     |
| `--phone <e164>`  | Also record a phone number on the profile.                             |
| `--country <iso>` | Country ISO code used when the profile has to be created by hand.      |
| `--revoke`        | Remove the role grant and demote the profile back to `customer`.       |
| `--delete-user`   | With `--revoke`, also delete the auth user.                            |
| `--no-audit`      | Skip the `admin_actions_log` entry, which keeps the account deletable. |

### Revoke an account

```bash
supabase/scripts/create-superuser.sh --email admin@safeshift.app --revoke --delete-user
```

### Troubleshooting

- **`This account has no active admin or fleet-owner role.`** — the grant is
  missing or expired. Run the script again, or check
  `select * from public.admin_roles where profile_id = <profile id>;`.
- **"The email already exists but the user could not be found."** — the script
  looks the user up through `public.profiles`, because the Admin API list
  endpoint (`GET /auth/v1/admin/users`) can fail with
  `500 Database error finding users` on a large auth schema. If the profile
  row is missing too, create the account with a different email.
- **"Could not delete the auth user: the audit trail still references it."** —
  `public.admin_actions_log.admin_profile_id` is `ON DELETE RESTRICT`, so an
  admin with audit history can never be deleted. The account is de-privileged
  instead. Pass `--no-audit` on creation to keep it deletable.
- **"The supplied key has role 'anon', not 'service_role'."** — you passed the
  anon or publishable key. The script needs the service role key.
- **"Target '…' is not a hosted Supabase project."** — a warning, not an
  error. It fires when the URL is not `*.supabase.co`, so you are running
  against the local stack.
- **`ENV=dev` pointing at a hosted project** — `scripts/sync-dart-defines.sh`
  refuses this, because `ENV=dev` makes the apps fall back to the local
  Supabase stack when no URL is supplied. Use `ENV=staging` or `ENV=prod`.
- **A server-only key in the client-safe section** —
  `scripts/sync-dart-defines.sh` refuses this too, so the service role key
  can never reach an app bundle.

Full reference: [hosted Supabase runbook](docs/runbooks/running-apps-and-hosted-supabase-testing.md).

## Catalogue icons

The vehicle categories and cargo types are database rows, and their artwork
lives in the public `catalog-icons` storage bucket. The artwork is committed
to the repository and uploaded with one command:

```bash
corepack pnpm catalog:icons:dry-run   # list the files
corepack pnpm catalog:icons           # upload them
```

The script reads the service role key from `supabase/functions/.env.local`
and never prints it. `vehicle_types.icon_url` and `cargo_types.icon_url`
hold the path inside the bucket (`vehicle/pickup.svg`), so the same row works
on the local stack, on staging, and in production — the apps resolve it
against their own Supabase project URL.

### Managing the catalogue

The admin console manages both catalogues at **Catalogue** (`/catalog`),
under the _Marketplace_ group in the sidebar: add a row, edit it, activate or
deactivate it, and delete it while nothing references it yet.

Nothing is hard-coded in the mobile apps, so a row that is not in the
database is a row the apps never show. Deactivating every row empties the
booking flow; an empty catalogue shows an explanation rather than a blank
screen.

To add a vehicle type or cargo type, add the row, add the SVG under
`supabase/storage/catalog-icons/`, and upload it. See
[the Phase 2 architecture note](docs/architecture/0009-phase-2-verification-vehicles-cargo-fleets.md).

## Workspace commands

| Command                         | Purpose                                          |
| ------------------------------- | ------------------------------------------------ |
| `corepack pnpm dev`             | Run all persistent JS/TS dev tasks               |
| `corepack pnpm build`           | Build shared types, web and admin console        |
| `corepack pnpm typecheck`       | Typecheck all TypeScript packages                |
| `corepack pnpm lint`            | Lint all TypeScript packages                     |
| `corepack pnpm flutter:analyze` | Analyze all Flutter/Dart packages                |
| `corepack pnpm flutter:test`    | Test all Flutter/Dart packages                   |
| `corepack pnpm flutter:format`  | Format all Dart source                           |
| `corepack pnpm db:types`        | Regenerate Supabase TypeScript types             |
| `corepack pnpm catalog:icons`   | Upload the catalogue icons to Supabase Storage   |
| `corepack pnpm test`            | Run the admin console tests                      |
| `corepack pnpm format:check`    | Check formatting, as CI does                     |
| `corepack pnpm check`           | Typecheck, lint, build, Flutter analyze and test |

## Environment

Never commit real secrets.

```bash
cp supabase/functions/.env.local.example supabase/functions/.env.local
cp apps/web/.env.example apps/web/.env.local
```

No script reads the root `.env.example`; it only lists variable names.

### One credential file

`supabase/functions/.env.local` is the **single source of truth** for every
credential in the repository. It has two sections:

| Section     | Contains                                                            | Used by                    |
| ----------- | ------------------------------------------------------------------- | -------------------------- |
| Client-safe | Supabase URL + publishable key, Google Maps key, Firebase config    | mobile apps, admin console |
| Server-only | Supabase service role key, shared gates, payment/SMS/email/FCM keys | Edge Functions only        |

The client-side files are **generated** from the client-safe section, so the
service role key can never end up in an app bundle:

```bash
scripts/sync-dart-defines.sh          # regenerate
scripts/sync-dart-defines.sh --check  # fail if anything is out of date
```

It writes `apps/*/dart_defines.local.json`, `apps/*/.env.local`,
`apps/*/.env.hosted-test`, `apps/*/ios/Flutter/Secrets.xcconfig` and
`apps/admin-console/.env.local`. The script
refuses to run if the anon key is actually a service role key, if `ENV=dev`
points at a hosted project, or if a server-only key appears in the
client-safe section.

To run the mobile apps against a hosted project, see
[Mobile apps against a hosted Supabase project](#mobile-apps-against-a-hosted-supabase-project).

- Flutter `.env.example` and `.env.local` files are not read at runtime. The
  apps only see values passed as dart-defines.
- Browser-safe values only use `NEXT_PUBLIC_*`.
- The Supabase `service_role` key is server-only and belongs in Supabase Vault or
  Edge Function secrets.
- Provider keys for FCM, Meseji, Brevo, and Snippe remain server
  secrets. Mobile builds receive only public Supabase/Firebase client values
  through `--dart-define`.
- Staging is a separate Supabase project seeded with configuration only; see
  [Database migrations and seed data](#database-migrations-and-seed-data).

### Web app and admin console against a hosted Supabase project

Each Next.js app reads its settings from a git-ignored `.env.local` file in its
own folder. Next.js loads that file at startup, so restart `dev` (or rebuild)
after you change it.

| App           | File                            | How it is filled                            |
| ------------- | ------------------------------- | ------------------------------------------- |
| Admin console | `apps/admin-console/.env.local` | generated by `scripts/sync-dart-defines.sh` |
| Web app       | `apps/web/.env.local`           | by hand; the sync script does not write it  |

#### 1. Get the project URL and anon key

In the Supabase dashboard, open **Project Settings → API** (on newer
dashboards, **Data API** and **API Keys**) and copy:

- **Project URL**: `https://<project-ref>.supabase.co`
- **anon / publishable key**: safe to ship to the browser

Or from the CLI:

```bash
npx --yes supabase projects api-keys --remote=<project-ref>
```

Never use the `service_role` / secret key in either app. The sync script refuses
to write it, and the admin console never reads it.

#### 2. Admin console

Put the hosted values in the client-safe section of the canonical file, with
`ENV` set to `staging` or `prod`. `ENV` defaults to `dev`, and the script stops
if `ENV=dev` points at a hosted URL.

```bash
# supabase/functions/.env.local
ENV=staging
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

Then generate the console's file (requires `jq`):

```bash
pnpm creds:sync     # runs scripts/sync-dart-defines.sh
pnpm creds:check    # confirms every generated file is up to date
```

This writes `apps/admin-console/.env.local` with:

| Variable                        | Value                                                            |
| ------------------------------- | ---------------------------------------------------------------- |
| `NEXT_PUBLIC_SUPABASE_URL`      | the project URL                                                  |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | the anon / publishable key; required, the build fails without it |
| `NEXT_PUBLIC_SITE_URL`          | `http://localhost:3001`, the console's own address               |

Every sync overwrites this file, so do not edit it by hand. One optional
variable is not generated; set it in your shell or in the deployment settings:

| Variable              | Default         | Effect                                                                                                                                                                                        |
| --------------------- | --------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CONSOLE_2FA_METHODS` | `authenticator` | Comma-separated methods offered on `/mfa`, e.g. `authenticator,sms,email`. Add `sms` only once `MESEJI_API_KEY` is set on the project, and `email` once `BREVO_API_KEY` / `BREVO_SENDER` are. |

Signing in also needs an admin account on that project; see
[Hosted admin accounts](#hosted-admin-accounts).

#### 3. Web app

```bash
cp apps/web/.env.example apps/web/.env.local
```

Set the same two values in `apps/web/.env.local`:

```bash
NEXT_PUBLIC_SUPABASE_URL=https://<project-ref>.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

This file does not follow the canonical file. When you switch projects, update
it yourself as well as running the sync.

#### 4. Deployed builds

`.env.local` files are never committed, so a hosting provider cannot see them.
Set the same variables in each app's environment settings on the provider,
with `NEXT_PUBLIC_SITE_URL` set to the console's public URL. Next.js inlines
`NEXT_PUBLIC_*` values at build time, so redeploy after you change them.

### Mobile apps against a hosted Supabase project

The customer and driver apps read their configuration at **compile time**
from dart-defines. They do not read any `.env` file. Two things go wrong if you
run plain `flutter run`:

- With `ENV=dev` and no Supabase values, the app **quietly connects to a local
  Supabase stack** (`127.0.0.1:54321`) instead of your hosted project.
- With no Google client IDs, Google sign-in falls back to a browser tab
  instead of the native account sheet.

So always run the apps through the launcher, which passes every value for you.

#### 1. Fill in the client-safe section of the canonical file

All values go in `supabase/functions/.env.local` (start from
`supabase/functions/.env.local.example`):

| Variable                       | Where to find it                                                                                                                   | Without it                                   |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------- |
| `ENV`                          | `staging` or `prod` for a hosted project                                                                                           | defaults to `dev`; sync refuses a hosted URL |
| `SUPABASE_URL`                 | Supabase → Project Settings → API → Project URL                                                                                    | launcher stops                               |
| `SUPABASE_ANON_KEY`            | Supabase → Project Settings → API → anon / publishable key                                                                         | launcher stops                               |
| `GOOGLE_WEB_CLIENT_ID`         | Google Cloud → APIs & Services → Credentials → the **Web** OAuth client also set in Supabase → Authentication → Providers → Google | Google sign-in opens a browser               |
| `GOOGLE_IOS_CLIENT_ID`         | the **iOS** OAuth client for the app's bundle ID (ends in `.apps.googleusercontent.com`)                                           | on iOS, Google sign-in opens a browser       |
| `GOOGLE_MAPS_API_KEY`          | Google Cloud → Credentials, restricted to the Android/iOS Maps SDKs                                                                | maps and place search do not load            |
| `FIREBASE_API_KEY`             | Firebase console → Project settings → General → Your apps                                                                          | push notifications are disabled              |
| `FIREBASE_APP_ID`              | same place                                                                                                                         | push notifications are disabled              |
| `FIREBASE_MESSAGING_SENDER_ID` | same place                                                                                                                         | push notifications are disabled              |
| `FIREBASE_PROJECT_ID`          | same place                                                                                                                         | push notifications are disabled              |
| `FIREBASE_STORAGE_BUCKET`      | same place (optional)                                                                                                              | —                                            |
| `MOCK_MODE`                    | `true` opens the driver app's design-only mock flows                                                                               | `false`                                      |

All of these are public client identifiers, not secrets. The server-only
section of the file is never copied into an app.

#### 2. Run the app

```bash
pnpm mobile:customer                       # customer app, default device
pnpm mobile:driver -- -d <device-id>       # driver app on a specific device
pnpm mobile:customer -- --release          # any other `flutter run` flags
```

`scripts/run-mobile.sh` regenerates the client files from the canonical file,
stops if the Supabase URL or anon key is missing, warns about each optional
feature that is not configured, then runs
`flutter run --dart-define-from-file=dart_defines.local.json`.

To run from an IDE or build a release, pass the same file yourself:

```bash
pnpm creds:sync
cd apps/customer-mobile
flutter build apk --dart-define-from-file=dart_defines.local.json
```

##### Release builds

Google Play refuses a build signed with the debug key. Create one upload
keystore per app and keep a backup of it outside this computer:

```bash
cd apps/customer-mobile/android
keytool -genkey -v -keystore upload-keystore.jks -storetype JKS \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
cp key.properties.example key.properties    # then enter the passwords
cd ..
flutter build appbundle --release --dart-define-from-file=dart_defines.local.json
```

The keystore and `key.properties` are git-ignored. Without `key.properties` the
release build falls back to the debug key and prints a warning. Register the
SHA-1 of the upload key, and of the Play app signing key, for Google sign-in.
iOS is signed in Xcode with your Apple team.

#### 3. Native Google sign-in setup

The client IDs are not enough on their own. Google also has to recognise each
app build:

- **Android:** in Google Cloud, create an **Android** OAuth client for each
  app's package name, with the SHA-1 of the signing key you build with
  (`cd apps/<app>/android && ./gradlew signingReport`). Debug and release keys
  have different SHA-1s, so register both. The app only sends the Web client
  ID; the Android client is matched by package name and SHA-1.
- **iOS:** the sync writes `ios/Flutter/Secrets.xcconfig` with
  `GOOGLE_REVERSED_CLIENT_ID`, derived from `GOOGLE_IOS_CLIENT_ID`. `Info.plist`
  registers it as the URL scheme the Google sheet returns to. Do not edit that
  file by hand.
- **Supabase:** in Authentication → Providers → Google, add both the Web and
  iOS client IDs to the authorized client IDs so Supabase accepts the ID token.

## Google Maps server key

The Google Cloud credential named **Maps Platform API key** is the API key.
Create one for the server and a **different, restricted** one for the mobile apps:
`GOOGLE_MAPS_API_KEY` is built into the apps, so an unrestricted key must never go
there. The server key is `GOOGLE_MAPS_SERVER_API_KEY`:

1. In Google Cloud Console, enable **Geocoding API** and **Routes API**.
2. Open **APIs & Services → Credentials → Maps Platform API key**.
3. Set **Application restrictions** to **None**.
4. If you restrict the key by API, select **Geocoding API** and **Routes API**.
5. Copy the key.

`Maps Platform API key` is only the credential name; it can call any enabled
Maps Platform API. The API restriction list shows only APIs that are already
enabled in the project. If **Geocoding API** or **Routes API** is missing from
that list, enable it first in **APIs & Services → Library**, then reopen the key.
You can also leave the key unrestricted while testing and restrict it afterward.

Run the commands below from the repository root. They use the local-only
`apps/customer-mobile/.env.hosted-test` file for the hosted test project. The
key is written to `supabase/functions/.env.local`, which is gitignored, and to
the hosted Edge Function secrets. No real secret is committed.

Load the hosted test project and prompt for the server key:

```bash
export TEST_SUPABASE_URL="$(sed -n 's/^SUPABASE_URL=//p' apps/customer-mobile/.env.hosted-test)"
export TEST_PROJECT_REF="$(printf '%s' "$TEST_SUPABASE_URL" | sed -E 's#^https://([^.]+)\.supabase\.co/?$#\1#')"
export TEST_ANON_KEY="$(sed -n 's/^SUPABASE_ANON_KEY=//p' apps/customer-mobile/.env.hosted-test)"

printf 'Google Maps server key: '
read -rs MAPS_SERVER_KEY
printf '\n'
```

Test **Geocoding API**. Stop if the status is not `OK`:

```bash
printf 'Geocoding API: '
curl -sS --get 'https://maps.googleapis.com/maps/api/geocode/json' \
  --data-urlencode 'address=Kariakoo Market, Dar es Salaam' \
  --data-urlencode "key=$MAPS_SERVER_KEY" |
python3 -c '
import json, sys
d = json.load(sys.stdin)
print(d.get("status"), "|", (d.get("results") or [{}])[0].get("formatted_address", ""))
raise SystemExit(0 if d.get("status") == "OK" else 1)
'
```

Test **Routes API**. Stop if the condition is not `ROUTE_EXISTS`:

```bash
printf 'Routes API: '
curl -sS -X POST 'https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix' \
  -H 'Content-Type: application/json' \
  -H "X-Goog-Api-Key: $MAPS_SERVER_KEY" \
  -H 'X-Goog-FieldMask: originIndex,destinationIndex,duration,distanceMeters,status,condition' \
  -d '{"origins":[{"waypoint":{"location":{"latLng":{"latitude":-6.8180,"longitude":39.2700}}}}],"destinations":[{"waypoint":{"location":{"latLng":{"latitude":-6.7750,"longitude":39.2250}}}}],"travelMode":"DRIVE","routingPreference":"TRAFFIC_AWARE"}' |
python3 -c '
import json, sys
d = json.load(sys.stdin)
if isinstance(d, dict):
    print(d)
    raise SystemExit(1)
e = d[0] if d else {}
print(e.get("condition"), "|", e.get("distanceMeters"), "|", e.get("duration"))
raise SystemExit(0 if e.get("condition") == "ROUTE_EXISTS" else 1)
'
```

Store the key locally and in the hosted test project, then deploy the Maps
functions:

```bash
# Replaces this one line; the other credentials in the file stay.
touch supabase/functions/.env.local
sed -i.bak '/^GOOGLE_MAPS_SERVER_API_KEY=/d' supabase/functions/.env.local
rm supabase/functions/.env.local.bak
printf '\nGOOGLE_MAPS_SERVER_API_KEY=%s\n' "$MAPS_SERVER_KEY" >> supabase/functions/.env.local

npx --yes supabase secrets set --remote="$TEST_PROJECT_REF" \
  GOOGLE_MAPS_SERVER_API_KEY="$MAPS_SERVER_KEY"
npx --yes supabase functions deploy maps-geocode --remote="$TEST_PROJECT_REF"
npx --yes supabase functions deploy maps-distance --remote="$TEST_PROJECT_REF"
npx --yes supabase functions deploy maps-route --remote="$TEST_PROJECT_REF"
unset MAPS_SERVER_KEY
```

Test the deployed functions with the hosted test OTP user. This uses the test
phone and Test OTP configured for the hosted test project only:

```bash
USER_JWT="$(curl -sS -X POST "$TEST_SUPABASE_URL/auth/v1/verify" \
  -H "apikey: $TEST_ANON_KEY" \
  -H "Content-Type: application/json" \
  -d '{"type":"sms","phone":"+255712345678","token":"123456"}' \
  | python3 -c 'import json,sys; print(json.load(sys.stdin).get("access_token",""))')"

if [ -z "$USER_JWT" ]; then
  echo 'No JWT returned. Check the hosted Test OTP configuration.'
else
  curl -sS -X POST "$TEST_SUPABASE_URL/functions/v1/maps-geocode" \
    -H "apikey: $TEST_ANON_KEY" \
    -H "Authorization: Bearer $USER_JWT" \
    -H "Content-Type: application/json" \
    -d '{"address":"Kariakoo Market, Dar es Salaam"}' | python3 -m json.tool

  curl -sS -X POST "$TEST_SUPABASE_URL/functions/v1/maps-distance" \
    -H "apikey: $TEST_ANON_KEY" \
    -H "Authorization: Bearer $USER_JWT" \
    -H "Content-Type: application/json" \
    -d '{"origins":[{"lat":-6.8180,"lng":39.2700}],"destinations":[{"lat":-6.7750,"lng":39.2250}],"mode":"driving"}' | python3 -m json.tool
fi
```

Expected results:

- `maps-geocode` returns a formatted address.
- `maps-distance` returns `distance_km` and `duration_min`.
- `Google Maps API key is not configured` means the hosted secret was not set.
- `The provided API key is invalid` or `API_KEY_INVALID` means the key was
  copied incorrectly or deleted. Copy it again from Google Cloud Credentials.
- `REQUEST_DENIED` or `PERMISSION_DENIED` means billing, API enablement, or key
  restrictions are wrong.

Clean up the shell variables:

```bash
unset USER_JWT TEST_ANON_KEY TEST_SUPABASE_URL TEST_PROJECT_REF
```

The mobile key goes in `GOOGLE_MAPS_API_KEY`. `pnpm creds:sync` copies it into the
Android manifests and iOS app delegates, which are committed, so restrict it in
Google Cloud to the two app package names (with their SHA-1s), the iOS bundle
IDs, and the Maps SDKs.

## Shared code rules

- `packages/shared-types` is the contract between Postgres, Edge Functions, and
  web. Regenerate it with `pnpm db:types` after schema changes.
- `packages/shared-flutter` holds only cross-app design tokens, formatters,
  domain primitives, and client helpers. App-specific widgets stay in the apps.
- Apps must not import from another app. Shared code goes through `packages/`.
- `supabase/functions` is the only place service-role code runs.
- Migrations are append-only; never edit an applied migration in a deployed
  environment.

## CI

`.github/workflows/ci.yml` runs four jobs:

1. Node workspace: frozen install, typecheck, lint, tests, formatting, build.
2. Edge Functions: `deno task verify` (check, lint, test).
3. Flutter workspace: Melos bootstrap, analyze, test.
4. Database gates: Supabase start, reset, every SQL gate, then the Phase 8 and
   Phase 9 integration scripts.

## Documentation

- `docs/architecture/0001-repository-structure.md` — monorepo layout
- `docs/architecture/0002-database-schema.md` — schema design
- `docs/architecture/0003-rls-policies.md` — access model
- `docs/architecture/0004-environments.md` — environments and secrets
- `docs/architecture/0005-security-compliance-baseline.md` — security baseline
- `docs/architecture/0008`–`0013` — Phase 1–6 design records
- `docs/architecture/0014-monorepo-conventions.md` — workspace tooling
- `docs/architecture/0015`–`0016` — Phase 7 integration and Edge Functions
- `docs/architecture/0016-phase-9-remaining-flows.md` — Phase 9 marketplace flows
- `docs/architecture/0017-phase-8-client-integration.md` — Phase 8 mobile clients
- `docs/architecture/0017-admin-configuration-console.md`,
  `0018-fleet-owner-operations.md` — console settings and fleets
- `docs/google-oauth-login-setup.md` — Google sign-in
- `docs/runbooks/platform-initial-setup.md` — first setup in the console
- `docs/runbooks/payment-provider-activation.md` — switching Snippe on
- `docs/testing/` — manual test scripts
- `supabase/functions/README.md` — every Edge Function
- `docs/runbooks/phase-8-staging-and-qa.md` — staging setup and manual QA
- `docs/runbooks/running-apps-and-hosted-supabase-testing.md` — run all apps and
  test against a hosted Supabase test project

## License

See `LICENSE`.
