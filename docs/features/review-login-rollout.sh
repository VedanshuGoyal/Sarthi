#!/usr/bin/env bash
#
# review-login rollout — turn on the test login for PhonePe's app review:
# one customer number signs in to Mātali with OTP 123456 and gets no SMS
# (docs/features/matali-domain.md, "Review login"). Customer app only.
#
# The OWNER runs it from the laptop, after main is pushed:
#
#   REVIEW_LOGIN_PHONE=+91XXXXXXXXXX bash docs/features/review-login-rollout.sh
#   REVIEW_LOGIN_OFF=1 bash docs/features/review-login-rollout.sh   # after approval
#
# Steps (stops at the first failure; safe to run again):
#   1. origin/main allows the code 123456 (older servers refuse to boot with it)
#   2. prod: fast-forward to origin/main + server/deploy/redeploy.sh. Refuses if
#      main carries any other server change (that ships with its own rollout).
#   3. /etc/sarthi/sarthi.env: REVIEW_LOGIN_PHONE / REVIEW_LOGIN_OTP=123456.
#      Backed up, restarted; restored if /readyz doesn't come back.
#   4. smoke: OTP request 202 and verify 200 for the review number
#   5. number + code saved to ~/Documents/MOJUD_Keys/sarthi-review-login.env
#
# Rollback:
#   env    — ssh vultr: cp /etc/sarthi/sarthi.env.bak-<stamp> /etc/sarthi/sarthi.env
#            && systemctl restart sarthi
#   server — the change only relaxes a boot check; no rollback needed.
#   Off:     REVIEW_LOGIN_OFF=1 (removes both vars, restarts).
set -euo pipefail

SLUG="review-login"
CODE="123456"
API="https://api.matali.in"
REVIEW_FILE="$HOME/Documents/MOJUD_Keys/sarthi-review-login.env"
# Server files this rollout may ship; anything else on main needs its own.
# Commas, not spaces: ssh joins and re-splits its arguments on spaces.
ALLOWED="server/internal/config/config.go,server/internal/config/config_test.go,server/internal/service/auth_service_test.go"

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

# --- off ----------------------------------------------------------------------
if [ "${REVIEW_LOGIN_OFF:-0}" = 1 ]; then
  log "Review login off"
  ssh vultr bash -s -- "$STAMP" <<'REMOTE'
set -euo pipefail
E=/etc/sarthi/sarthi.env; B="$E.bak-$1"
grep -q '^REVIEW_LOGIN_' "$E" || { echo "    already off"; exit 0; }
cp -p "$E" "$B"
sed -i '/^REVIEW_LOGIN_PHONE=/d; /^REVIEW_LOGIN_OTP=/d' "$E"
systemctl restart sarthi
for _ in $(seq 30); do
  curl -fsS localhost:8080/readyz >/dev/null 2>&1 && { echo "    restarted, ready (backup $B)"; exit 0; }
  sleep 1
done
echo "    not ready in 30 s; restoring the old env" >&2
cp -p "$B" "$E"; systemctl restart sarthi
exit 1
REMOTE
  expect_status 200 "$API/readyz"
  log "Done: review login is off"
  exit 0
fi

# --- the number -----------------------------------------------------------------
PHONE="${REVIEW_LOGIN_PHONE:-}"
if [ -z "$PHONE" ] && [ -f "$REVIEW_FILE" ]; then
  PHONE="$(grep -E '^REVIEW_LOGIN_PHONE=' "$REVIEW_FILE" | cut -d= -f2-)"
fi
[ -n "$PHONE" ] || die "give the number: REVIEW_LOGIN_PHONE=+91XXXXXXXXXX bash $0"
[[ "$PHONE" =~ ^\+91[6-9][0-9]{9}$ ]] || die "REVIEW_LOGIN_PHONE must look like +91XXXXXXXXXX"

# --- 1. what ships is what was pushed ------------------------------------------
timeout 60 git -C "$REPO_ROOT" fetch -q origin || die "git fetch origin failed or timed out"
if git -C "$REPO_ROOT" show origin/main:server/internal/config/config.go | grep -q 'c.Code == "123456"'; then
  die "origin/main still refuses the code 123456 — push the review-login change first"
fi
WANT="$(git -C "$REPO_ROOT" rev-parse --short=12 origin/main)"
log "Shipping $SLUG at $WANT"

# --- 2. server ----------------------------------------------------------------
ssh vultr bash -s -- "$WANT" "$ALLOWED" <<'REMOTE'
set -euo pipefail
WANT=$1; ALLOWED=",$2,"
cd /root/mojud/Sarthi
git fetch -q origin
other=""
for f in $(git diff --name-only HEAD "$WANT" -- server); do
  case "$ALLOWED" in *",$f,"*) ;; *) other="$other $f" ;; esac
done
[ -z "$other" ] || { echo "main has other server changes; ship them with their own rollout first:$other" >&2; exit 1; }
if [ -z "$(git diff --name-only HEAD "$WANT" -- server)" ]; then
  echo "==> server already has the change"
  git merge -q --ff-only "$WANT"
  exit 0
fi
echo "==> fast-forward to $WANT"
git merge -q --ff-only "$WANT"
echo "==> redeploy"
server/deploy/redeploy.sh
REMOTE

# --- 3. settings ----------------------------------------------------------------
log "sarthi.env: review login for the number ending ${PHONE: -4}"
ssh vultr bash -s -- "$STAMP" "$PHONE" "$CODE" "${REVIEW_LOGIN_ACCOUNT_OK:-0}" <<'REMOTE'
set -euo pipefail
E=/etc/sarthi/sarthi.env; B="$E.bak-$1"
# First turn-on for this number: it must not open someone's real account.
if ! grep -qx "REVIEW_LOGIN_PHONE=$2" "$E"; then
  n="$(cd /tmp && sudo -u postgres psql -d sarthi -At -c "SELECT count(*) FROM users WHERE phone_e164 = '$2'")"
  if [ "$n" != 0 ] && [ "$4" != 1 ]; then
    echo "    $2 already has a customer account; pick another number" >&2
    echo "    (or REVIEW_LOGIN_ACCOUNT_OK=1 if that account is yours to share)" >&2
    exit 1
  fi
  echo "    customer accounts on this number: $n"
fi
cp -p "$E" "$B"
set_env() {
  if grep -q "^$1=" "$E"; then sed -i "s|^$1=.*|$1=$2|" "$E"; else printf '%s=%s\n' "$1" "$2" >> "$E"; fi
}
set_env REVIEW_LOGIN_PHONE "$2"
set_env REVIEW_LOGIN_OTP "$3"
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

# --- 4. from outside ------------------------------------------------------------
log "Smoke checks"
expect_status 200 "$API/readyz"
expect_status 202 "$API/auth/otp" -H 'Content-Type: application/json' \
  -d "{\"phoneE164\":\"$PHONE\"}"
expect_status 200 "$API/auth/otp/verify" -H 'Content-Type: application/json' \
  -d "{\"phoneE164\":\"$PHONE\",\"code\":\"$CODE\"}"

# --- 5. keep a note -------------------------------------------------------------
(umask 077; printf 'REVIEW_LOGIN_PHONE=%s\nREVIEW_LOGIN_OTP=%s\n' "$PHONE" "$CODE" > "$REVIEW_FILE")
log "Done: $PHONE signs in to Mātali with OTP $CODE (saved in $REVIEW_FILE)"
