#!/usr/bin/env bash
# ============================================================================
# SafeShift — run a Flutter app with the credentials from the canonical file.
#
# Regenerates the client files from supabase/functions/.env.local, reports
# which optional features (Google sign-in, push, Maps) are not configured, then
# runs `flutter run --dart-define-from-file=dart_defines.local.json`.
#
# Usage:
#   scripts/run-mobile.sh customer [flutter run args...]
#   scripts/run-mobile.sh driver -d <device-id>
#   scripts/run-mobile.sh customer --release
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

warn() { printf '\033[0;33mwarn:\033[0m %s\n' "$1" >&2; }
die()  { printf '\033[0;31merror:\033[0m %s\n' "$1" >&2; exit 1; }

case "${1:-}" in
  customer) APP_DIR="$REPO_ROOT/apps/customer-mobile" ;;
  driver)   APP_DIR="$REPO_ROOT/apps/driver-mobile" ;;
  *) die "Usage: scripts/run-mobile.sh <customer|driver> [flutter run args...]" ;;
esac
shift
# pnpm forwards a literal "--" (`pnpm mobile:customer -- -d <id>`); flutter
# would read it as end-of-options and take "-d" as the target file.
[[ "${1:-}" == "--" ]] && shift

command -v flutter >/dev/null 2>&1 || die "flutter is not on your PATH."
command -v jq >/dev/null 2>&1 || die "jq is required."

"$SCRIPT_DIR/sync-dart-defines.sh"

DEFINES="$APP_DIR/dart_defines.local.json"
[[ -f "$DEFINES" ]] || die "$DEFINES was not generated."

value() { jq -r --arg k "$1" '.[$k] // ""' "$DEFINES"; }

ENV_VALUE="$(value ENV)"
if [[ -z "$(value SUPABASE_URL)" || -z "$(value SUPABASE_ANON_KEY)" ]]; then
  # The app silently falls back to the local stack when ENV=dev and these are
  # empty, so stop here rather than run against the wrong backend.
  die "SUPABASE_URL and SUPABASE_ANON_KEY must be set in supabase/functions/.env.local."
fi

printf '\n'
[[ -n "$(value GOOGLE_WEB_CLIENT_ID)" ]] ||
  warn "GOOGLE_WEB_CLIENT_ID is empty: Google sign-in opens a browser instead of the native sheet."
[[ -n "$(value GOOGLE_IOS_CLIENT_ID)" ]] ||
  warn "GOOGLE_IOS_CLIENT_ID is empty: on iOS, Google sign-in opens a browser instead of the native sheet."
if [[ -z "$(value FIREBASE_API_KEY)" || -z "$(value FIREBASE_APP_ID)" ||
      -z "$(value FIREBASE_MESSAGING_SENDER_ID)" || -z "$(value FIREBASE_PROJECT_ID)" ]]; then
  warn "Firebase values are incomplete: push notifications are disabled."
fi
[[ -n "$(value GOOGLE_MAPS_API_KEY)" ]] ||
  warn "GOOGLE_MAPS_API_KEY is empty: maps and place search will not load."

printf '\033[0;36m==>\033[0m Running %s (ENV=%s, %s)\n\n' \
  "${APP_DIR#$REPO_ROOT/}" "$ENV_VALUE" "$(value SUPABASE_URL)"

cd "$APP_DIR"
exec flutter run --dart-define-from-file=dart_defines.local.json "$@"
