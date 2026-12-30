# SafeShift Web

A placeholder: one page that shows the shared job statuses. It reads no data yet.
The customer web app and business portal are not built. The admin console is a
separate app, `apps/admin-console`.

## Workspace

This app is the `@safeshift/web` package in the root pnpm workspace. It consumes
`@safeshift/shared-types` through `workspace:*`.

```bash
# from the repo root
corepack pnpm install
corepack pnpm dev:web
```

The app runs at <http://localhost:3000>.

## Environment

```bash
cp apps/web/.env.example apps/web/.env.local
```

For a hosted project, set these in `apps/web/.env.local`:

```bash
NEXT_PUBLIC_SUPABASE_URL=https://<project-ref>.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

Both values are under **Project Settings → API** in the Supabase dashboard.
`scripts/sync-dart-defines.sh` does not write this file, so update it yourself
when you switch projects. See
[Web app and admin console against a hosted Supabase project](../../README.md#web-app-and-admin-console-against-a-hosted-supabase-project).

Never put the `service_role` key in a `NEXT_PUBLIC_*` variable.

## Commands

```bash
corepack pnpm --filter @safeshift/web dev
corepack pnpm --filter @safeshift/web build
corepack pnpm --filter @safeshift/web typecheck
corepack pnpm --filter @safeshift/web lint
```

Server-side admin writes must go through Edge Functions. Do not ship the
service-role key to the browser.
