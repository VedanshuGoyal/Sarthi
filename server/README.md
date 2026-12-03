# Sarthi backend

Go REST API for phone-number registration, backed by PostgreSQL (the source of
truth for accounts). Real-time GPS/matchmaking lives in `internal/memstore`.

## Run it (local development)

Local development uses Docker for Postgres only — the Go server runs on the
host. (Production is different: the VPS runs everything natively, no Docker —
see [Deploying to a VPS](#deploying-to-a-vps).)

The one-liner, which starts Postgres, waits for it, applies every migration and
then runs the server:

```bash
./scripts/run-backend.sh
# → listening on :8080
```

Or by hand:

```bash
# 1. Start Postgres (creates the full schema on first boot).
docker compose up -d

# 2. Point the server at it and run.
export DATABASE_URL='postgres://sarthi:sarthi@localhost:5432/sarthi?sslmode=disable'
go run ./cmd/server
# → listening on :8080
```

On macOS the Docker daemon comes from Colima — see [SETUP.md](../SETUP.md).

The compose file seeds the schema via Postgres' init hook, which only fires on
an **empty** data volume. If you already have a DB and a new migration lands,
use `./scripts/run-backend.sh` (it replays all of them, idempotently) or apply
it by hand as below.

### SMS OTP (Fast2SMS)

OTP delivery uses the [Fast2SMS managed-OTP API](https://docs.fast2sms.com/reference/send-otp):
Fast2SMS generates, texts, and verifies the code, so the backend stores no OTP
state. Set both variables to enable it:

```bash
export FAST2SMS_API_KEY='your-fast2sms-api-key'   # dashboard → Dev API → API Key
export FAST2SMS_OTP_ID='your-otp-template-id'      # a registered OTP template
```

Leave them unset for local dev/CI: the server logs a warning and accepts the
fixed dev code `123456`.

### Review login (app review)

For a payment gateway's app review, one customer number can sign in with a
fixed code and no SMS. Set both or neither; the driver app is unaffected.

```bash
export REVIEW_LOGIN_PHONE='+91XXXXXXXXXX'   # gets no SMS
export REVIEW_LOGIN_OTP='NNNNNN'            # 6 random digits, never 123456
```

Wrong codes and the hourly cap count as for any number. Unset both after
the review.

### Map search (Ola Maps)

The apps' place search talks to Ola Maps with short-lived bearer tokens they
fetch from `GET /maps/token`. The OAuth client secret lives only here, so
nothing extractable ships in an app build or the web bundle. Set both from the
Ola Maps console (cloud.olakrutrim.com → Ola Maps → project credentials):

```bash
export OLA_MAPS_CLIENT_ID='your-client-id'
export OLA_MAPS_CLIENT_SECRET='your-client-secret'
```

Leave them unset and `/maps/token` answers 503 `maps_not_configured`; the app
then shows "Map search isn't set up yet." `./scripts/run-backend.sh` picks both
up from `server/.env`.

### Ride payments (PhonePe, UPI only)

The customer pays Mātali for a completed ride by UPI through PhonePe's payment
gateway (Standard Checkout v2, mobile SDK). Mātali keeps `COMMISSION_PERCENT` of
each payment and pays drivers the rest by bank transfer, recorded from the back
office. PhonePe's order-status API is the only proof of payment — the webhook,
the app's return from checkout and a 2-minute sweep all just re-ask it.

```bash
export PHONEPE_ENV=SANDBOX                 # or PRODUCTION
export PHONEPE_CLIENT_ID='…'               # dashboard → Developer Settings
export PHONEPE_CLIENT_SECRET='…'
export PHONEPE_CLIENT_VERSION=1
export PHONEPE_MERCHANT_ID='…'
export PHONEPE_WEBHOOK_USERNAME='…'        # what the dashboard webhook was created with
export PHONEPE_WEBHOOK_PASSWORD='…'
export COMMISSION_PERCENT=13               # Mātali's cut; 13 when unset
export ADMIN_TOKEN="$(openssl rand -hex 32)"  # back office
```

Webhook URL to register in the dashboard: `https://<api-domain>/payments/phonepe/webhook`
(events `checkout.order.completed`, `checkout.order.failed`, SHA256 auth).
Without the PhonePe variables the payment routes answer 503
`payments_not_configured`.

| Method | Path | Notes |
| ------ | ---- | ----- |
| POST | `/me/bookings/{id}/payment` | Opens a UPI checkout for a completed ride → `{checkout:{environment, merchantId, orderId, token, …}}` for the app's PhonePe SDK. 409 `already_paid` / `booking_state` |
| POST | `/me/bookings/{id}/payment/sync` | Re-checks the ride's open checkouts with PhonePe → `{booking}` (`paymentStatus` `due`/`paid`) |
| GET | `/me/bookings` | Also every `{booking}` reply (cancel, end, rating, payment sync). A booking paid in the app has `payment.totalPaise` (the whole payment) and `payment.lines` `[{bookingId, kind: "ride"\|"cancellation_fee", label, amountPaise}]`: every booking of the customer's that one payment paid, this one included, oldest first |
| POST | `/payments/phonepe/webhook` | PhonePe → us; `Authorization: SHA256(username:password)` |
| GET | `/admin/payouts/due[?format=csv]` | Bearer `ADMIN_TOKEN`. Per driver: rides paid and not paid out, share after commission, bank details. CSV for a bank bulk upload; keep its `as_of` |
| POST | `/admin/payouts` | Bearer `ADMIN_TOKEN`. `{driverId, reference: "<bank UTR>", asOf}` → marks those rides paid out; audited; "payout sent" push (`payout_sent`) to the driver |
| POST | `/me/bookings` | Optional `Idempotency-Key` header (the app sends a UUID per attempt). 202 new; 200 `{id, duplicate:true}` for a repeat (same key, or same trip within 10 min). Never refused for money owed: unpaid rides and fees are carried into the next payment (`carriedPaise`). From user app build 10 (`X-App: user_app`, `X-Build` ≥ 10) every trip type must name a whole `car` (plate, type, gearbox), else 400 `car_required`; older builds still book multi-stop without one (any gearbox). `tripType` is `roundTrip`, `oneWay`, `multiStop` or `payAsYouGo` (no hours: `details` = `pickup`, `scheduledAt`, `car` and the rate shown, `minFarePaise` / `includedMinutes` / `perMinutePaise`; another rate → 400 `fare_mismatch`; always needs a `car`). A pay-as-you-go booking or ride carries `meter` `{minFarePaise, includedMinutes, perMinutePaise}` plus, once completed, `minutes`, `timePaise`, `nightPaise` (they sum to `farePaise`); it has no `hours`, `fareBreakdown` or `bookedFarePaise`. Spec: `docs/features/pay-as-you-go.md` |
| GET | `/driver/payouts` | Driver session. `{payouts:[{id, amountPaise, rides, reference, createdAt}]}`, newest first, ≤ 50 |
| GET | `/admin/bookings[?status=&date=&from=&to=]` | Bearer `ADMIN_TOKEN`. Status `requested`/`expired`/`accepted`/`arrived`/`in_progress`/`completed`/`cancelled`/`unpaid`; IST dates `YYYY-MM-DD`. ≤ 200, with customer and driver phones |
| POST | `/admin/bookings/{id}/assign` | `{driverId}` → gives an open ride to a cleared driver (gearbox and clash checked; skips the 30-min cutoff). 409 `ride_unavailable` / `driver_not_cleared` / `transmission_mismatch` / `ride_clash` |
| POST | `/admin/bookings/{id}/cancel` | `{reason}` (required) → cancelled by `ops`, any step before completed; customer and driver pushed |
| POST | `/admin/bookings/{id}/settle` | `{mode: "cash"\|"waived", reason}` → a completed, unpaid ride marked paid without the gateway (`paid_paise` = commission = 0; never in a payout). 409 `booking_state` |
| GET | `/admin/payments/attention` | `{paidTwice, stalePending}`: completed orders for an already-paid ride (refund by hand) and orders pending over 24 h |
| GET | `/admin/actions[?target=&limit=]` | The audit trail (`admin_actions`): actor from the page's `X-Admin-Actor`, action, target, details |

`KYC_AUTO_CLEAR=true` lets a driver whose Aadhaar, licence and bank all name
the same person through at submission; unset (the launch default), every
submission waits for a reviewer.

If you already have Postgres, apply the migration manually instead of step 1:

```bash
psql "$DATABASE_URL" -f migrations/0001_create_users.up.sql
psql "$DATABASE_URL" -f migrations/0002_create_sessions.up.sql
# or, with golang-migrate:
migrate -path migrations -database "$DATABASE_URL" up
```

## Endpoints

| Method | Path                | Body                                              | Notes |
| ------ | ------------------- | ------------------------------------------------- | ----- |
| POST   | `/auth/otp`         | `{ "phoneE164": "+919876543210" }`                | Sends OTP via Fast2SMS (dev code `123456` when no provider is configured) |
| POST   | `/auth/otp/resend`  | `{ "phoneE164": "+919876543210" }`                | Re-sends the last OTP (provider enforces window/attempt limits) |
| POST   | `/auth/otp/verify`  | `{ "phoneE164": "...", "code": "123456" }`        | Login-or-register. 401 on wrong code. Existing number → `{registered:true, token, user}` (logged in); new number → `{registered:false, registrationTicket}` (collect a profile, then register with the ticket) |
| POST   | `/auth/register`    | `{ "phoneE164", "name", "email", "dateOfBirth", "registrationTicket" }` | `dateOfBirth` is `YYYY-MM-DD`; 201 → `{registered:true, token, user}`, 409 if phone taken. `registrationTicket` (from verify) is required from user_app build 9 / driver_app build 8 (`X-Build`), and once a ticket build verified the number; builds without `X-Build` keep the phone-only pass. 401 `otp_not_verified` otherwise. `/driver/auth/*` works the same |
| GET    | `/auth/me`          | — (Bearer token)                                  | The authenticated user's account. 401 without a valid token |
| POST   | `/auth/logout`      | — (Bearer token)                                  | Revokes the caller's session token |
| GET    | `/maps/token`       | — (Bearer token)                                  | `{accessToken, expiresIn}` — an Ola Maps token minted server-side (cached, shared across users until ~5 min before expiry). 503 `maps_not_configured` without credentials, 502 `maps_unavailable` if Ola refuses |
| GET    | `/users`            | — (Bearer `ADMIN_TOKEN`)                          | All accounts, newest first (back office; 404 when `ADMIN_TOKEN` is unset) |
| GET    | `/admin/stats`      | — (Bearer `ADMIN_TOKEN`)                          | Ops dashboard counts: customers/drivers, drivers by KYC status, on duty, bookings by status (`expired` derived like `/me/bookings`), completed rides + gross fare + commission for today / 7 / 30 IST days, payouts due. Spec: `docs/features/admin-stats.md` |
| GET    | `/healthz`          | —                                                 | Liveness |
| GET    | `/app/config`       | —                                                 | Public. `{apps:{user_app:{minBuild, latestBuild, downloadUrl}, driver_app:{…}}}` |

Authenticated endpoints expect the session token as `Authorization: Bearer <token>`.

### App builds (client compatibility contract)

APKs are side-loaded, so old builds stay in the field. Both apps send
`X-App: user_app|driver_app` and `X-Build: <the +N of pubspec's version>` on
every request (0 for a debug run).

- A build below its app's minimum gets **426** `{error, code:"update_required", downloadUrl}`, and the app shows its update screen.
- Never blocked: requests without the headers (builds from before the contract), build 0, and `/healthz`, `/readyz`, `/app/config`, `/admin*`, `/users`, the PhonePe webhook and the DigiLocker redirect.
- The access log adds `app` and `build` to requests that send them. Requests without the headers are tallied at info level once an hour.

```bash
export MIN_BUILD_USER_APP=0        # 0 (default) = observe only
export MIN_BUILD_DRIVER_APP=0
export LATEST_BUILD_USER_APP=8     # newest published build, for /app/config
export LATEST_BUILD_DRIVER_APP=7
export APP_DOWNLOAD_URL=https://matali.in   # the default
```

## Check all registered accounts

Once the server is running and you've registered from the app:

```bash
# Via the API:
curl -s localhost:8080/users | jq

# Or straight from the database:
psql "$DATABASE_URL" -c \
  "SELECT id, phone_e164, name, email, date_of_birth, created_at FROM users ORDER BY created_at DESC;"
```

## Smoke test without the app

```bash
curl -s -XPOST localhost:8080/auth/otp -d '{"phoneE164":"+919876543210"}'
curl -s -XPOST localhost:8080/auth/otp/verify -d '{"phoneE164":"+919876543210","code":"123456"}'
curl -s -XPOST localhost:8080/auth/register \
  -d '{"phoneE164":"+919876543210","name":"Asha Sharma","email":"asha@example.com","dateOfBirth":"2000-01-01"}' | jq
curl -s localhost:8080/users | jq
```

## Notes

- OTP delivery goes through Fast2SMS when `FAST2SMS_API_KEY`/`FAST2SMS_OTP_ID`
  are set; otherwise a fixed dev code (`123456`) is accepted. The provider is an
  outbound adapter in `internal/sms/fast2sms`, wired via `service.WithOTPSender`.
- Ola Maps tokens come from the outbound adapter `internal/maps/olamaps`
  (client-credentials grant, one cached token, single refresh under a mutex),
  behind `service.MapsService`.
- Auth uses opaque bearer tokens. On login/registration the server mints a
  session, writes it to PostgreSQL (durable source of truth) **and** an in-memory
  `memstore.SessionCache` (the hot path — `/auth/me` etc. validate from memory,
  no DB hit). On boot the cache is warmed from the DB so tokens survive a
  restart. Sessions expire after `service.DefaultSessionTTL` (30 days); expired
  rows are not yet swept (add a periodic job before production).
- `/users` is intentionally open for development. Put it behind admin auth before
  shipping.
- Migrations are versioned in `migrations/` and should be reviewed by a human
  before production (column types, indexing, constraints).

## Deploying to a VPS

**No Docker in production.** The VPS runs Go, PostgreSQL 17 and Caddy directly
under systemd; Docker is a local-development convenience only. Everything is
scripted and idempotent:

```bash
# On a fresh Ubuntu 24.04 box, with a DNS A record already pointing at it:
git clone git@github.com:VedanshuGoyal/Sarthi.git
cd Sarthi/server
cp .env.prod.example .env.prod   # fill in DOMAIN, POSTGRES_PASSWORD, FAST2SMS_*, OLA_MAPS_*
sudo deploy/setup-vps.sh
```

That provisions Go, Postgres, the database, migrations, the `sarthi` systemd
unit, Caddy (Let's Encrypt TLS, REST + WebSocket), and the firewall — then
health-checks the result and prints your `API_BASE_URL`.

To ship a new version afterwards:

```bash
sudo deploy/redeploy.sh --pull   # builds, swaps, health-checks, auto-rollback
```

Re-running `setup-vps.sh` is the intended way to apply a config change, and
individual phases can be run by name (`sudo deploy/setup-vps.sh migrations`).

Full runbook, operational commands and gotchas: **[deploy/README.md](deploy/README.md)**.

Before opening this up beyond your own testing: put `/users` behind auth (see
note above), and add a periodic sweep for expired sessions.
