#!/bin/bash
set -euo pipefail

PROJECT_ID="stockmanagement-27af8"
cd "$(dirname "$0")"

echo "=== 3. Building Flutter Web App ==="
# `flutter build web` never prunes: deferred-import chunks from earlier builds
# survive in build/web (and, because .dart_tool restores them, even survive an
# `rm -rf build/web`). They then get listed in flutter_service_worker.js, so the
# service worker downloads and caches dead code. A measured 25 of 76 part files
# (~714 KB) were orphaned this way. `flutter clean` is the only reliable prune.
flutter clean
flutter build web --release

echo "=== 3b. Building the static marketing site ==="
# MUST run after `flutter build web`, and MUST run before deploying. It moves
# the Flutter shell from index.html to app.html (so a crawlable homepage can
# live at "/"), renders the marketing pages, repoints the service worker at
# /app, and writes sitemap.xml and robots.txt. Deploying without this step
# publishes a site with no indexable content at all — which is the state this
# whole directory exists to fix.
SEO_STRICT=1 node seo/build.mjs

echo "=== 3c. Packing the app for opening without internet ==="
# Last step that touches build/web: the pack must hold the files exactly as
# they are deployed. Anything changed after it stops the copy from installing.
node scripts/build_offline_app.mjs

echo "=== 3d. Validating built web assets ==="
node scripts/check_web_assets.mjs --built

echo "=== 4. Deploying Firestore rules, indexes, and Firebase Hosting ==="
command -v firebase >/dev/null 2>&1 || {
  echo "ABORT: firebase CLI not found. Install firebase-tools@16.0.1 globally (matching CI)." >&2
  exit 1
}
firebase deploy --only firestore:rules,firestore:indexes,hosting --project "$PROJECT_ID"

echo "=== 5. Post-deploy HTTP checks ==="
SITE="https://smartshelfkart.com"
fail=0
probe() { curl -s -o /dev/null -w '%{http_code} %{content_type}' "$SITE$1"; }
for missing in /no-such-page /main.dart.js_9999.part.js; do
  got=$(probe "$missing")
  case "$got" in
    404*) echo "  ok    $missing -> $got" ;;
    *)    echo "  FAIL  $missing -> $got (expected 404)" >&2; fail=1 ;;
  esac
done
for real in / /app /robots.txt /app_worker.js; do
  got=$(probe "$real")
  case "$got" in
    200*) echo "  ok    $real -> $got" ;;
    *)    echo "  FAIL  $real -> $got (expected 200)" >&2; fail=1 ;;
  esac
done
[ "$fail" -eq 0 ] || { echo "Post-deploy checks failed." >&2; exit 1; }

echo "=== Deployment Complete ==="
