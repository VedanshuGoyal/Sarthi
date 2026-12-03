#!/usr/bin/env bash
#
# publish-apps.sh — put the latest release APKs on the download page,
# https://matali.in (served by Caddy on the VPS from /var/www/mojud-apps;
# apps.mojud.life and www.matali.in redirect there).
#
#   ./scripts/build-user-app-apk.sh && ./scripts/build-driver-app-apk.sh
#   ./scripts/publish-apps.sh            # render + upload
#   ./scripts/publish-apps.sh --dry-run  # render into scripts/apps-page/dist only
#
# Renders scripts/apps-page/index.template.html with each app's version, size
# and SHA-256, plus a QR code for the page, then rsyncs the page, icons and
# APKs to the server. APK file names carry the version so phones never serve a
# stale cached download.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAGE_URL="https://matali.in/"
REMOTE="vultr:/var/www/mojud-apps/"
SRC="$REPO_ROOT/scripts/apps-page"
DIST="$SRC/dist"

version_of() { grep -m1 '^version:' "$REPO_ROOT/apps/$1/pubspec.yaml" | awk '{print $2}' | cut -d+ -f1; }
size_of() { du -m "$1" | awk '{printf "%d MB", $1}'; }
sha_of() { sha256sum "$1" | cut -d' ' -f1; }

USER_APK_SRC="$REPO_ROOT/scripts/user_app-release.apk"
DRIVER_APK_SRC="$REPO_ROOT/scripts/driver_app-release.apk"
for f in "$USER_APK_SRC" "$DRIVER_APK_SRC"; do
  [ -f "$f" ] || { echo "❌ Missing $f — build it first." >&2; exit 1; }
done

USER_VERSION="$(version_of user_app)"
DRIVER_VERSION="$(version_of driver_app)"
USER_APK="matali-${USER_VERSION}.apk"
DRIVER_APK="matali-saathi-${DRIVER_VERSION}.apk"

rm -rf "$DIST" && mkdir -p "$DIST"
cp "$USER_APK_SRC" "$DIST/$USER_APK"
cp "$DRIVER_APK_SRC" "$DIST/$DRIVER_APK"
cp "$REPO_ROOT/apps/user_app/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" "$DIST/matali-icon.png"
cp "$REPO_ROOT/apps/driver_app/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" "$DIST/matali-saathi-icon.png"
cp "$SRC/og-card.png" "$DIST/og-card.png"   # link preview; source is og-card.html
# Policies: /terms and /privacy (linked from both apps' sign-up), /refunds and
# /contact (linked from the page). MOJUD, the business that runs Mātali,
# publishes the full set on mojud.life. A Mātali draft still holding
# [[placeholders]] is never published; its address forwards to MOJUD's page.
# Refunds and contact always do.
forward_to() { # forward_to <dir> <title> <url>
  mkdir -p "$DIST/$1"
  cat > "$DIST/$1/index.html" <<HTML
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$2 | Mātali</title>
<link rel="canonical" href="$3">
<meta http-equiv="refresh" content="0; url=$3">
</head><body><p>Mātali is run by MOJUD. <a href="$3">$2</a></p></body></html>
HTML
}
for page in terms privacy; do
  if grep -q '\[\[' "$SRC/legal/$page.html"; then
    echo "⚠️  /$page forwards to mojud.life: scripts/apps-page/legal/$page.html still has [[placeholders]]." >&2
    case $page in
      terms) forward_to terms "Terms of service" "https://mojud.life/terms.html" ;;
      privacy) forward_to privacy "Privacy policy" "https://mojud.life/privacy.html" ;;
    esac
  else
    mkdir -p "$DIST/$page" && cp "$SRC/legal/$page.html" "$DIST/$page/index.html"
  fi
done
forward_to refunds "Refunds and cancellation" "https://mojud.life/refunds.html"
forward_to contact "Contact us" "https://mojud.life/contact.html"

QR_SVG="$(qrencode -t SVG -m 1 --foreground=0B2239 -o - "$PAGE_URL" | sed '1{/^<?xml/d}')"

USER_VERSION="$USER_VERSION" DRIVER_VERSION="$DRIVER_VERSION" \
USER_APK="$USER_APK" DRIVER_APK="$DRIVER_APK" \
USER_SIZE="$(size_of "$DIST/$USER_APK")" DRIVER_SIZE="$(size_of "$DIST/$DRIVER_APK")" \
USER_SHA="$(sha_of "$DIST/$USER_APK")" DRIVER_SHA="$(sha_of "$DIST/$DRIVER_APK")" \
UPDATED="$(date '+%-d %b %Y')" QR_SVG="$QR_SVG" \
python3 - "$SRC/index.template.html" "$DIST/index.html" <<'PY'
import os, sys
src, dst = sys.argv[1], sys.argv[2]
html = open(src).read()
for key in ("USER_VERSION", "DRIVER_VERSION", "USER_APK", "DRIVER_APK", "USER_SIZE",
            "DRIVER_SIZE", "USER_SHA", "DRIVER_SHA", "UPDATED", "QR_SVG"):
    html = html.replace("{{" + key + "}}", os.environ[key])
open(dst, "w").write(html)
PY

echo "📄 Rendered $DIST ($USER_APK, $DRIVER_APK)"
if [ "${1:-}" = "--dry-run" ]; then exit 0; fi

# A publish removes every older file from the site (--delete), and with it
# any link to an older APK. KEEP_APKS names files already on the site that
# must stay: PhonePe is reviewing the app from the matali-1.8.0.apk link, so
# that file is kept until they answer. `KEEP_APKS= ./scripts/publish-apps.sh`
# keeps nothing.
KEEP_APKS="${KEEP_APKS-matali-1.8.0.apk}"
keep=()
for apk in $KEEP_APKS; do keep+=(--exclude="$apk"); done
rsync -az --delete "${keep[@]}" --chmod=D755,F644 "$DIST/" "$REMOTE"
[ ${#keep[@]} -eq 0 ] || echo "🔒 Kept on the site: $KEEP_APKS"
echo "✅ Published → $PAGE_URL"
