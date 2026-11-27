#!/usr/bin/env bash
#
# matali-domain rollout — move the web addresses to matali.in and turn on the
# review login (docs/features/matali-domain.md). Built from
# .claude/skills/sarthi-feature/rollout-template.sh.
#
# The OWNER runs it from the laptop, after DNS is set and main is pushed:
#
#   bash docs/features/matali-domain-rollout.sh
#   REVIEW_LOGIN_PHONE=+91XXXXXXXXXX bash docs/features/matali-domain-rollout.sh
#   PUBLISH_APPS=1 bash docs/features/matali-domain-rollout.sh   # APKs built first
#
# Before running, in Cloudflare (matali.in zone), all DNS only (grey cloud):
#   - delete the two GoDaddy parking A records on matali.in
#   - A    matali.in      -> the box (the same IP as api.mojud.life)
#   - A    api            -> the box
#   - CNAME www           -> matali.in (already there)
#
# Steps (stops at the first failure; safe to run again):
#   1. local HEAD == origin/main
#   2. DNS: matali.in, www.matali.in and api.matali.in reach the box
#   3. Caddy: api.matali.in joins the API site; the apps.mojud.life site
#      becomes matali.in; apps.mojud.life and www.matali.in redirect to
#      matali.in. Backed up, validated, reloaded; restored if invalid.
#   4. git pull + server/deploy/redeploy.sh. This ships all of main, so the
#      payments fixes from payments-review-rollout.sh go out too
#      (HUMAN REVIEW REQUIRED: payments, already merged in c777c16).
#   5. /etc/sarthi/sarthi.env: APP_DOWNLOAD_URL=https://matali.in and, when a
#      review number is given, REVIEW_LOGIN_PHONE / REVIEW_LOGIN_OTP. The
#      code is random, kept in ~/Documents/MOJUD_Keys/sarthi-review-login.env
#      and never printed. Restarted; restored if /readyz doesn't come back.
#   6. smoke checks from outside
#   7. scripts/publish-apps.sh if PUBLISH_APPS=1 (build the APKs first with
#      API_DOMAIN=api.matali.in)
#
# Rollback:
#   Caddy  — ssh vultr: cp /etc/caddy/Caddyfile.bak-<stamp> /etc/caddy/Caddyfile
#            && systemctl reload caddy
#   server — git checkout <previous> && server/deploy/redeploy.sh on the box
#   env    — cp /etc/sarthi/sarthi.env.bak-<stamp> /etc/sarthi/sarthi.env
#            && systemctl restart sarthi
#   Review login off: remove REVIEW_LOGIN_* from sarthi.env, restart.
set -euo pipefail

SLUG="matali-domain"
PUBLISH_APPS="${PUBLISH_APPS:-0}"
API_NEW="https://api.matali.in"
API_OLD="https://api.mojud.life"
SITE="https://matali.in"
REVIEW_FILE="$HOME/Documents/MOJUD_Keys/sarthi-review-login.env"

REPO_ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
STAMP="$(date +%Y%m%d-%H%M%S)"

log() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# expect_status <code> <url> [curl args…]
expect_status() {
  local want=$1 url=$2; shift 2
  local got
  got="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$@" "$url")"
  [ "$got" = "$want" ] || die "$url → HTTP $got (want $want)"
  echo "  ok $want  $url"
}

# expect_redirect <url> <location>
expect_redirect() {
  local got
  got="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 15 "$1")"
  [ "$got" = "301 $2" ] || die "$1 → $got (want 301 $2)"
  echo "  ok 301  $1 → $2"
}

# --- review login values (optional) -------------------------------------------
REVIEW_PHONE="${REVIEW_LOGIN_PHONE:-}"
REVIEW_CODE=""
if [ -z "$REVIEW_PHONE" ] && [ -f "$REVIEW_FILE" ]; then
  REVIEW_PHONE="$(grep -E '^REVIEW_LOGIN_PHONE=' "$REVIEW_FILE" | cut -d= -f2-)"
fi
if [ -n "$REVIEW_PHONE" ]; then
  [[ "$REVIEW_PHONE" =~ ^\+91[6-9][0-9]{9}$ ]] || die "REVIEW_LOGIN_PHONE must look like +91XXXXXXXXXX"
  if [ -f "$REVIEW_FILE" ] && grep -q "^REVIEW_LOGIN_PHONE=$REVIEW_PHONE\$" "$REVIEW_FILE"; then
    REVIEW_CODE="$(grep -E '^REVIEW_LOGIN_OTP=' "$REVIEW_FILE" | cut -d= -f2-)"
  fi
  if [ -z "$REVIEW_CODE" ]; then
    REVIEW_CODE="$(python3 -c 'import secrets
while (c := f"{secrets.randbelow(10**6):06d}") == "123456": pass
print(c)')"
    (umask 077; printf 'REVIEW_LOGIN_PHONE=%s\nREVIEW_LOGIN_OTP=%s\n' "$REVIEW_PHONE" "$REVIEW_CODE" > "$REVIEW_FILE")
  fi
  [[ "$REVIEW_CODE" =~ ^[0-9]{6}$ ]] || die "bad REVIEW_LOGIN_OTP in $REVIEW_FILE"
fi

# --- 1. what ships is what was pushed ----------------------------------------
timeout 60 git -C "$REPO_ROOT" fetch -q origin || die "git fetch origin failed or timed out"
[ -z "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=no)" ] \
  || die "uncommitted changes in tracked files — commit or stash first"
[ "$(git -C "$REPO_ROOT" rev-parse HEAD)" = "$(git -C "$REPO_ROOT" rev-parse origin/main)" ] \
  || die "local HEAD is not origin/main — push (or pull) first"
WANT="$(git -C "$REPO_ROOT" rev-parse --short=12 origin/main)"
log "Shipping $SLUG at $WANT"

# --- 2. DNS -------------------------------------------------------------------
log "DNS: matali.in, www and api reach the box"
ssh vultr bash -s <<'REMOTE'
set -euo pipefail
want="$(getent ahostsv4 api.mojud.life | awk 'NR==1{print $1}')"
[ -n "$want" ] || { echo "can't resolve api.mojud.life" >&2; exit 1; }
bad=0
for h in matali.in www.matali.in api.matali.in; do
  got="$(getent ahostsv4 "$h" | awk '{print $1}' | sort -u | tr '\n' ' ')"
  if [ "$got" = "$want " ]; then
    echo "    ok $h"
  else
    echo "    $h → ${got:-nothing}; want only the box (same as api.mojud.life)" >&2
    bad=1
  fi
done
[ "$bad" = 0 ] || { echo "fix the matali.in records in Cloudflare (DNS only), wait a minute, run again" >&2; exit 1; }
REMOTE

# --- 3. Caddy -----------------------------------------------------------------
log "Caddy: api.matali.in, matali.in, redirects"
ssh vultr bash -s -- "$STAMP" <<'REMOTE'
set -euo pipefail
F=/etc/caddy/Caddyfile
B="$F.bak-$1"; cp -p "$F" "$B"
python3 - "$F" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read(); orig = s

# The API site: answer on api.matali.in too (api.mojud.life stays).
if "api.matali.in" not in s:
    api = re.compile(r"^\{\$DOMAIN\}\s*\{[ \t]*$", re.M)
    if len(api.findall(s)) != 1:
        sys.exit("the API site block isn't in the expected shape; edit it by hand")
    s = api.sub("{$DOMAIN}, api.matali.in {", s)
    print("    API site: + api.matali.in")

# The download page: its site becomes matali.in; the old name and www redirect.
if not re.search(r"^matali\.in\s*\{", s, re.M):
    apps = re.compile(r"^apps\.mojud\.life\s*\{[ \t]*$", re.M)
    if len(apps.findall(s)) != 1:
        sys.exit("the apps.mojud.life block isn't in the expected shape; edit it by hand")
    s = apps.sub("matali.in {", s)
    s = s.rstrip("\n") + (
        "\n\n# The old download address and www: everyone lands on matali.in\n"
        "# (docs/features/matali-domain.md).\n"
        "apps.mojud.life, www.matali.in {\n"
        "\tredir https://matali.in{uri} permanent\n"
        "}\n")
    print("    download page: matali.in; apps.mojud.life + www redirect")

if s == orig:
    print("    already done")
open(p, "w").write(s)
PY
set -a; . /etc/sarthi/caddy.env; set +a
if caddy validate --config "$F" --adapter caddyfile >/tmp/caddy-validate.log 2>&1; then
  if cmp -s "$F" "$B"; then rm -f "$B"; else systemctl reload caddy; echo "    reloaded (backup $B)"; fi
else
  cp -p "$B" "$F"
  tail -5 /tmp/caddy-validate.log
  echo "    validate failed; the old file is back" >&2
  exit 1
fi
REMOTE

# HTTPS certificates for the new names are fetched in the background.
log "Waiting for the matali.in certificates"
certs=0
for _ in $(seq 24); do
  if curl -fsS -o /dev/null --max-time 10 "$SITE/" && curl -fsS -o /dev/null --max-time 10 "$API_NEW/readyz"; then
    certs=1; echo "  ok"; break
  fi
  sleep 5
done
[ "$certs" = 1 ] || die "matali.in or api.matali.in has no working HTTPS after 2 min; see: ssh vultr journalctl -u caddy -n 50"

# --- 4. server ----------------------------------------------------------------
ssh vultr bash -s -- "$WANT" <<'REMOTE'
set -euo pipefail
WANT=$1
cd /root/mojud/Sarthi
echo "==> git pull"
git pull --ff-only
GOT="$(git rev-parse --short=12 HEAD)"
[ "$GOT" = "$WANT" ] || { echo "prod is at $GOT, expected $WANT" >&2; exit 1; }
echo "==> redeploy"
server/deploy/redeploy.sh
REMOTE

# --- 5. settings ----------------------------------------------------------------
log "sarthi.env: APP_DOWNLOAD_URL${REVIEW_PHONE:+, review login}"
ssh vultr bash -s -- "$STAMP" "$SITE" "$REVIEW_PHONE" "$REVIEW_CODE" <<'REMOTE'
set -euo pipefail
E=/etc/sarthi/sarthi.env; B="$E.bak-$1"
cp -p "$E" "$B"
set_env() {
  if grep -q "^$1=" "$E"; then sed -i "s|^$1=.*|$1=$2|" "$E"; else printf '%s=%s\n' "$1" "$2" >> "$E"; fi
}
set_env APP_DOWNLOAD_URL "$2"
# ssh drops empty arguments, so with no review number $3/$4 are unset.
if [ -n "${3:-}" ]; then
  set_env REVIEW_LOGIN_PHONE "$3"
  set_env REVIEW_LOGIN_OTP "${4:?}"
fi
if cmp -s "$E" "$B"; then rm -f "$B"; echo "    already set"; exit 0; fi
systemctl restart sarthi
for _ in $(seq 30); do
  curl -fsS localhost:8080/readyz >/dev/null 2>&1 && { echo "    restarted, ready (backup $B)"; exit 0; }
  sleep 1
done
echo "    not ready in 30 s; restoring the old env" >&2
cp -p "$B" "$E"; systemctl restart sarthi
exit 1
REMOTE

# --- 6. from outside ------------------------------------------------------------
log "Smoke checks"
expect_status 200 "$SITE/"
expect_redirect "https://www.matali.in/" "$SITE/"
expect_redirect "https://apps.mojud.life/terms" "$SITE/terms"
expect_status 200 "$API_NEW/readyz"
expect_status 200 "$API_OLD/readyz"
curl -fsS --max-time 15 "$API_NEW/app/config" | python3 -c '
import json, sys
a = json.load(sys.stdin)["apps"]
assert all(v["downloadUrl"] == "https://matali.in" for v in a.values()), a
print("  ok /app/config downloadUrl https://matali.in")'
if [ -n "$REVIEW_PHONE" ]; then
  expect_status 202 "$API_NEW/auth/otp" -H 'Content-Type: application/json' \
    -d "{\"phoneE164\":\"$REVIEW_PHONE\"}"
  expect_status 200 "$API_NEW/auth/otp/verify" -H 'Content-Type: application/json' \
    -d "{\"phoneE164\":\"$REVIEW_PHONE\",\"code\":\"$REVIEW_CODE\"}"
  echo "  review login: number and code are in $REVIEW_FILE"
fi

# --- 7. apps ------------------------------------------------------------------
if [ "$PUBLISH_APPS" = 1 ]; then
  log "Publishing APKs"
  "$REPO_ROOT/scripts/publish-apps.sh"
  expect_status 200 "$SITE/terms/"
  expect_status 200 "$SITE/refunds/"
fi

log "Done: $SLUG at $WANT"
