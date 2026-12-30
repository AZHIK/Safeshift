# SafeShift Driver App

Driver-facing Flutter application for the SafeShift logistics marketplace (Dar es Salaam).

## What it does

The app is connected to Supabase through `supabase_flutter` and Riverpod:
driver profile and registration detection, availability and location updates,
realtime job offers with polling fallback, status advancement, delivery-code
verification, earnings, trips, documents, vehicle, ratings, storage uploads,
push-token registration, and `safeshift://` / `https://safeshift.app` deep
links. Hive provides cache-first offline rendering. Set `MOCK_MODE=true` to
open the design-only mock flows.

## Key design rule: single screen

The driver job flow lives on ONE route (`/home`). The map stays fixed and a
bottom sheet morphs in place through the states driven by `HomeNotifier`:

`offline → onlineIdle → onlineSearching → incomingJob → headingToPickup →
arrivedAtPickup → loading → inTransit → arrivedAtDestination → tripCompleted`

No `/job-request`, `/active-trip`, or `/trip-summary` routes exist. The bottom
navigation (Home, Trips, Earnings, Profile) is visible only while idle and is
hidden during an active job.

## Getting started

```sh
flutter pub get
flutter analyze
flutter test
```

Generated code (`*.g.dart`) is committed. After changing a `@riverpod` provider,
run `dart run build_runner build --delete-conflicting-outputs`.

## Environment and running

Configuration is compile-time through dart-defines; the app does not read
`.env` files at runtime. Plain `flutter run` with no defines quietly connects
to a local Supabase stack and uses browser-based Google sign-in.

To run against a hosted Supabase project with Google sign-in, Firebase push and
Maps configured:

1. Fill in the client-safe section of `supabase/functions/.env.local`
   (`ENV=staging`, Supabase URL and anon key, Google client IDs, Firebase and
   Maps keys).
2. From the repo root, run:

   ```sh
   pnpm mobile:driver                    # or: pnpm mobile:driver -- -d <device-id>
   ```

The launcher regenerates `dart_defines.local.json` and
`ios/Flutter/Secrets.xcconfig`, warns about anything missing, and runs
`flutter run --dart-define-from-file=dart_defines.local.json`. For release
builds, IDE launches and the Android SHA-1 setup Google sign-in needs, see
[Mobile apps against a hosted Supabase project](../../README.md#mobile-apps-against-a-hosted-supabase-project).
