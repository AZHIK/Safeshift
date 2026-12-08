# SafeShift Customer App

Customer-facing mobile app for **SafeShift** — a digital logistics marketplace
connecting customers in Dar es Salaam with verified drivers and trucks for
moves, deliveries, and commercial cargo.

This app lives in the SafeShift monorepo at `apps/customer-mobile/` alongside
the Driver app (`apps/driver-mobile/`) and web (`apps/web/`).

## Phase 8

The app is connected to Supabase through `supabase_flutter` and Riverpod:
phone OTP auth, quote and job creation, dispatch matching, live tracking,
delivery codes, history, storage uploads, push-token registration, and
`safeshift://` / `https://safeshift.app` deep links. Hive provides cache-first
offline rendering. The customer chooses cash or a mobile-money rail at booking;
after delivery, a mobile-money choice starts the server-owned payment prompt.
It only works when a verified payment provider is configured in the target
Supabase environment.

## Stack

Flutter (iOS + Android) with Riverpod, GoRouter, Supabase, Hive, Freezed +
json_serializable, flutter_hooks, cached_network_image, shimmer,
flutter_secure_storage, connectivity_plus, google_maps_flutter, geolocator,
image_picker, camera, Firebase Messaging, flutter_local_notifications,
flutter_native_splash, flutter_launcher_icons, intl, and logger.

## Getting started

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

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
   pnpm mobile:customer                    # or: pnpm mobile:customer -- -d <device-id>
   ```

The launcher regenerates `dart_defines.local.json` and
`ios/Flutter/Secrets.xcconfig`, warns about anything missing, and runs
`flutter run --dart-define-from-file=dart_defines.local.json`. For release
builds, IDE launches and the Android SHA-1 setup Google sign-in needs, see
[Mobile apps against a hosted Supabase project](../../README.md#mobile-apps-against-a-hosted-supabase-project).

**Note:** download the Poppins font files into `assets/fonts/` before building
— see the `fonts` section in `pubspec.yaml`.

## Project layout

Clean-architecture features under `lib/features/` (auth, home, ride, tracking,
history, profile) and shared primitives under `lib/core/`. Payment method
selection UI uses `lib/shared/payments/payment_methods.dart`; provider selection
and money movement remain server-owned.
