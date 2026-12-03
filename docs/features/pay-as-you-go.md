# Pay as you go

HUMAN REVIEW REQUIRED: fare maths (decides what the customer is charged).

| | |
|---|---|
| Slug | `pay-as-you-go` |
| Status | implemented (approved: owner, 2026-12-02; owner skipped the test-review gate, reviews the whole diff) |
| Components | server · user_app · driver_app |
| Risk flags | PAYMENTS (fare maths only; see Risk) |
| Versions | user_app `1.8.0+12` → `1.9.0+13` · driver_app `1.8.0+10` → `1.9.0+11`; released together with the design refresh as `1.10.0+14` / `1.10.0+12` |

## Goal

- A customer books a driver without saying how many hours, and pays for the time used.
- Today every booking needs hours (Round Trip), a destination (One-Way) or stops (Multi-Stop).

## Pricing

| | Standard car | Luxury car | Source |
|---|---|---|---|
| Minimum fare | ₹60 | ₹60 | owner, 2 Dec 2026 |
| Minutes it covers | first 15 | first 15 | owner, 2 Dec 2026 |
| Each minute after | ₹2 | ₹3 | owner, 2 Dec 2026 |
| Night (from 22:00) | ₹50 + ₹24 per night hour | same | today's rule, unchanged |

- Fare = ₹60 + per-minute rate × whole minutes past the first 15 + night charge.
- Minutes run from trip start (driver enters the OTP) to trip end. Seconds are dropped: 47 min 50 s is 47 min.
- Meter stops at 24 h (today's `maxHireHours`).
- Night charge counts the time actually driven from 22:00 on the booked day, a part hour as a whole one (21:30–21:50 pays none; 21:30–22:17 pays ₹50 + ₹24).
- No "booked hours", so no overtime rule and no "never more than booked" rule.
- Standard car: the same amounts as "₹30 to start + ₹2 a minute, at least ₹60" (the owner's first figure).

What the pick costs next to booked hours (booked figures = today's tariff in `trip_plan.go`):

| Time used | Pay as you go | Booked hours | Luxury PAYG | Luxury booked |
|---|---|---|---|---|
| up to 15 min | ₹60 | ₹139 | ₹60 | ₹196 |
| 30 min | ₹90 | ₹139 | ₹105 | ₹196 |
| 1 h | ₹150 | ₹139 | ₹195 | ₹196 |
| 2 h | ₹270 | ₹240 | ₹375 | ₹330 |
| 4 h | ₹510 | ₹440 | ₹735 | ₹550 |

## User stories

- As a customer, I can book a driver for a start time without choosing hours, and pay for the minutes used.
- As a customer, I see the rate before booking, the amount so far during the trip, and a receipt that adds up.
- As a driver, I can tell a pay-as-you-go request from an hourly one and see its rate before accepting.

## Contract

### Routes

No new routes. Existing ones take and return the new trip type.

| Method | Path | Auth | Request | 2xx | Errors |
|---|---|---|---|---|---|
| POST | `/me/bookings` | session | `tripType: "payAsYouGo"` | 202 `{id, status}` | 400 `fare_mismatch`, 400 `car_required`, 400 (too soon / unreadable) |
| GET | `/me/bookings`, `/me/bookings/{id}` | session | — | booking with `meter` | — |
| POST | `/me/bookings/{id}/end` | session | — | 200, fare by the minute | 409 `cannot_end` |
| POST | `/driver/rides/{id}/complete` | driver session | — | 200, fare by the minute | — |
| GET | `/driver/rides…` | driver session | — | ride with `meter` | — |

### JSON

Booking request:

```json
{
  "tripType": "payAsYouGo",
  "details": {
    "pickup": {"address": "12 MG Road", "point": {"latitude": 12.97, "longitude": 77.59}},
    "scheduledAt": "2026-12-03T05:00:00.000Z",
    "car": {"registration": "KA01AB1234", "carType": "sedan", "transmission": "manual"},
    "minFarePaise": 6000,
    "includedMinutes": 15,
    "perMinutePaise": 200
  }
}
```

Customer booking and driver ride, before the trip ends:

```json
{
  "tripType": "payAsYouGo",
  "farePaise": 6000,
  "fareEstimated": true,
  "meter": {"minFarePaise": 6000, "includedMinutes": 15, "perMinutePaise": 200}
}
```

After it ends (47 min, daytime):

```json
{
  "tripType": "payAsYouGo",
  "farePaise": 12400,
  "fareEstimated": false,
  "meter": {"minFarePaise": 6000, "includedMinutes": 15, "perMinutePaise": 200,
            "minutes": 47, "timePaise": 6400, "nightPaise": 0}
}
```

- Money: integer paise, key ends in `Paise`.
- `minFarePaise`, `includedMinutes`, `perMinutePaise` in the request: the rate the app showed. Must equal the server's rate for the car, else `fare_mismatch`. All left out → the server's rate.
- `car` is always required for this trip type (the rate depends on it).
- 45-minute lead applies, as for every booking.
- `meter`: only on `payAsYouGo`. `minutes` (all minutes used), `timePaise` (charge for minutes past `includedMinutes`) and `nightPaise` only once completed; `minFarePaise + timePaise + nightPaise == farePaise`.
- A stored booking is billed at the rate it was booked at (`details`), not a later tariff.
- Never on `payAsYouGo`: `hours`, `fareBreakdown`, `bookedFarePaise`.
- `endsAt` = start + 2 h (my pick). Planning only: keeps the driver's next ride 2 h 30 min clear. Apps don't show it for this trip type.
- Cancel rules unchanged: free before the driver arrives, ₹50 at the pickup.

### Error codes

| Status | `code` | When |
|---|---|---|
| 400 | `fare_mismatch` | `minFarePaise` / `includedMinutes` / `perMinutePaise` differ from the server's rate (existing code) |
| 400 | `car_required` | no complete car (existing code) |

## Migration

- None. `trip_type` is free text, the rate rides in `details`, and the final fare uses the existing `fare_paise`.

## Push notifications

No new types. Wording for this trip type:

| `type` | To | Title / body | Change |
|---|---|---|---|
| `ride_request` | drivers | "New ride request · from ₹60" / "Thu 3 Dec, 10:30 AM · Pay as you go, ₹2/min after 15 min · 3 km away" | title was the fare |
| `ride_ended_early` | driver | "The customer ended the trip. They pay ₹124 for 47 min." | no "(booked …)" |
| `ride_completed` | customer | unchanged ("Pay ₹124 by UPI in the app.") | — |
| receipt line label | customer | "Pay as you go · Thu 3 Dec" | — |

## App screens

### user_app

- Round Trip page, "How long?" section: a two-way switch **By the hour** / **Pay as you go**. By the hour stays the default and is unchanged.
- Pay as you go selected:
  - hours picker hidden; a line "₹60 for the first 15 minutes, then ₹2 a minute" (₹3 for a luxury car);
  - under it: "After 10 PM a night charge is added: ₹50, plus ₹24 for each hour or part of one.";
  - section subtitle becomes "No hours to book. Pay for the time you use.";
  - bottom bar shows "From ₹60" and the per-minute rate instead of the hourly estimate;
  - button books it; same pickup, start time and car fields, same hints (no pickup, no car, too soon).
- Activity card / ride details:
  - label "Pay as you go"; no hours, no "ends at";
  - before the trip: "From ₹60 · ₹2/min after 15 min";
  - during the trip: "47 min so far, about ₹124. Any night charge is added when the trip ends." — worked out on the phone from `startedAt` and `meter`, capped at 24 h;
  - "End trip now" dialog: "You pay ₹60 for the first 15 minutes, then ₹2 for each minute after." No overtime line;
  - completed: fare lines First 15 min, Extra time (32 min × ₹2), Night charge (when > 0), under the total — in Trip details while unpaid, on the receipt once paid; shown only when they add up to the fare.
- English + Hindi strings. Hindi: the trip is "जितना समय, उतना किराया"; the switch chip is "मिनट के हिसाब से" (the long name wrapped the switch at 360 dp).
- The page hands back either booking kind (`HireBooking`: `HourlyHire` / `PayAsYouGoHire`); Home still has three cards.

### driver_app

- New trip kind "Pay as you go" (requests feed, ride detail, history).
- Until the trip ends: "From ₹60 · ₹2/min after 15 min" under the start time; the amount reads ₹60 "minimum" (not "estimate").
- Once completed: the time used ("47 min"), the final fare, and a card with First 15 min / Extra time / Night charge.
- No "back at pickup by" time, no overtime line for this kind.
- English + Hindi strings.
- Builds before 11 show it as a plain "Trip · 2 h · ₹60*" (see Rollout).

## Acceptance tests

Each bullet becomes exactly one test, named here. Tests are written before code.

### Server unit (`go test ./...`)

All service tests are in `internal/service/pay_as_you_go_test.go`.

- [x] `TestParseTripPlan_payAsYouGo` — reads pickup, car, start time and rate; no hours; a stored booking keeps its rate; a fractional rate is unreadable.
- [x] `TestCheckBookable_payAsYouGoRate` — server rate accepted; no rate → server rate; wrong minimum, included minutes or per-minute, or only part of the rate → `ErrFareMismatch`; luxury car → ₹3/min.
- [x] `TestMeteredFare` — table: 0 min ₹60; 15 min ₹60; 16 min ₹62; 47 min 50 s ₹124; 60 min ₹150; luxury 60 min ₹195; night cases (started at night, ended before 22:00, ran into the night, booked day); 30 h capped at 24 h.
- [x] `TestFinalFare_payAsYouGo` — same amount whether the driver completes or the customer ends; the booked ₹60 neither caps the fare nor is charged twice.
- [x] `TestRecord_payAsYouGo` — stores `fare_paise` 6000, estimated; no car → `ErrCarRequired` even for an old build; tampered rate → `ErrFareMismatch`; too soon → `ErrBookingTooSoon`.
- [x] `TestEndEarly_payAsYouGo` — started 47 min ago → store gets 12400; no booked fare shown.
- [x] `TestComplete_payAsYouGo` — started 47 min ago → store gets 12400.
- [x] `TestCustomerBooking_payAsYouGoMeter` — requested: `meter` with the rate, no `hours` / `fareBreakdown`; completed: `meter` parts sum to `farePaise`, `fareEstimated` false, no `bookedFarePaise`; a fare set by hand shows no parts.
- [x] `TestDriverRide_payAsYouGoMeter` — same on the driver's ride, with a night charge.
- [x] `TestOverlaps_payAsYouGoHoldsTwoHours` — a ride 2 h 15 min later clashes; one 2 h 30 min later doesn't.
- [x] `TestRideRequestPush_payAsYouGo` — title "from ₹60", body names the trip and rate.
- [x] `TestRideEndedEarlyPush_payAsYouGo` — "They pay ₹124 for 47 min."
- [x] `TestPaymentLineLabel_payAsYouGo` — "Pay as you go · Thu 3 Dec".
- [x] `TestAdminBooking_payAsYouGoFareIsFinalOnceCompleted` — `/admin` shows "(est.)" only until the trip ends.
- [x] `TestSubmitBookingRoute_payAsYouGo` (`internal/api/pay_as_you_go_test.go`) — 202; 400 `fare_mismatch`; 400 `car_required`; `GET /me/bookings` JSON has `meter.minFarePaise`, `meter.includedMinutes`, `meter.perMinutePaise`.

### Repository SQL (`SARTHI_TEST_DATABASE_URL`, local docker DB, rolled back)

- None. No SQL changes.

### Flutter

Each bullet is a group of cases in that file.

- [x] user_app `test/ride/pay_as_you_go_fare_test.dart` — rate per car type; `fareFor(minutes)` at 0, 15, 16, 60.
- [x] user_app `test/ride/pay_as_you_go_booking_test.dart` — `toJson` matches the request above (`car` also carries its `id`, as Round Trip's does).
- [x] user_app `test/ride/booking_details_view_model_test.dart` — switching mode; `payAsYouGoFrom(pickup)` null until a car is picked and the start isn't too soon; by-the-hour booking unchanged.
- [x] user_app `test/ride/booking_details_screen_test.dart` — switch hides the hours picker and shows the rate and the night-charge line; confirm returns a pay-as-you-go booking.
- [x] user_app `test/ride/my_booking_test.dart` — parses `payAsYouGo` + `meter`; `overtimeFrom` null; `meterSoFarPaise(now)`.
- [x] user_app `test/ride/booking_repository_test.dart` — `submitPayAsYouGo` posts `tripType: payAsYouGo` with the idempotency key.
- [x] user_app `test/ride/pay_as_you_go_ride_details_test.dart` — in progress: minutes and amount so far; completed: fare lines sum; end-trip dialog wording.
- [x] user_app `test/home/home_screen_test.dart` — Home books a pay-as-you-go trip from the Round Trip card; still three cards.
- [x] user_app `test/l10n/hindi_*_test.dart` — the new screens at 320 and 360 dp in Hindi.
- [x] driver_app `test/rides/ride_test.dart` — `TripKind.payAsYouGo` from the wire; `meter` parsed; `overtimeFrom` null.
- [x] driver_app `test/rides/ride_format_test.dart` — span "Pay as you go"; fare "From ₹60 · ₹2/min after 15 min", final fare once completed.
- [x] driver_app `test/rides/pay_as_you_go_card_test.dart` — request card and detail show the label and rate, no "back at pickup".
- [x] driver_app `test/l10n/hindi_layout_test.dart` — pay-as-you-go rides at 320 and 360 dp in Hindi.

### Local e2e (`./scripts/e2e/run.sh`, step 11)

Scripted in `scripts/e2e/e2e.py` (fake PhonePe, local Docker Postgres). In short:

```bash
# customer +919999900001, driver +919999900011, OTP 123456 → $CUST, $DRV tokens
curl -s -X POST localhost:8080/me/bookings -H "Authorization: Bearer $CUST" \
  -H 'X-App: user_app' -H 'X-Build: 13' \
  -d '{"tripType":"payAsYouGo","details":{…,"minFarePaise":6000,"includedMinutes":15,"perMinutePaise":200}}'
# → 202 {"id":"…","status":"received"}
curl -s … -d '{…,"perMinutePaise":100}'                      # → 400 code fare_mismatch
curl -s localhost:8080/me/bookings -H "Authorization: Bearer $CUST"
# → tripType payAsYouGo, farePaise 6000, meter {minFarePaise 6000, includedMinutes 15, perMinutePaise 200}
# driver: accept → arrive → start (OTP) → complete
# → farePaise = 6000 + 200 × max(minutes − 15, 0), meter.minutes set, paymentStatus due
# customer checkout amount = farePaise (fake PhonePe)
```

## Risk

| Area | Touched? | Notes |
|---|---|---|
| Payments (PhonePe orders, webhook, commission, payouts) | **fare maths only** | `payment_*`, `payout_*`, commission, webhook code untouched. `finalFare` gains a per-minute branch; a bug there over- or under-charges → HUMAN REVIEW REQUIRED |
| Driver KYC | no | |
| Personal data in responses / logs / pushes | no | no new fields about people |
| New prod env vars | optional | `MIN_BUILD_DRIVER_APP=11` (see Rollout) |
| Auth scope | unchanged | same session routes |
| Luxury 1 h | — | ₹195 pay as you go vs ₹196 booked: no reason to book one luxury hour. Owner's call (a higher luxury minimum or rate fixes it) |
| Trip never ended | — | meter runs until driver or customer ends it, capped at 24 h (₹2,910 standard, plus the night charge). The watchdog's existing overrun alert fires 3 h after the 2 h block |

## Rollout

- Order: server first (backup → redeploy → health); both APKs and the env later, once PhonePe has approved the app.
- Why two steps: publishing removes older APKs from matali.in, and PhonePe is checking the app from the 1.8.0 APK link. The server alone changes nothing for 1.8.0 apps.
- Since 4 Dec 2026 `scripts/publish-apps.sh` keeps `matali-1.8.0.apk` on the site (`KEEP_APKS`), so a publish no longer breaks that link.
- Migrations: none.
- Script: `bash docs/features/pay-as-you-go-rollout.sh` = server → smoke (default). `PUBLISH_APPS=1 bash …` = the same, then publish APKs → env.
- Env changes (only with `PUBLISH_APPS=1`): `LATEST_BUILD_USER_APP=13`, `LATEST_BUILD_DRIVER_APP=11`, set after the APKs are published. `RAISE_DRIVER_MIN_BUILD=1` also sets `MIN_BUILD_DRIVER_APP=11` so every driver sees the rate, not "Trip · ₹60*" — off by default, owner's call.
- Smoke checks after deploy (none write): `/healthz`, `/readyz`; `POST /me/bookings` without a session → 401; `/admin` lists the `payAsYouGo` trip type (proves the new binary); with `PUBLISH_APPS=1`, `/app/config` shows the new builds.
- Rollback: binary auto-rollback in `redeploy.sh`. No DB change. Open `payAsYouGo` bookings would be unreadable to an older binary (skipped in lists), so cancel them from `/admin` first.

## Out of scope

- A 4th card on Home (the switch lives on the Round Trip page).
- Per-km pricing, live server-side meter.
- Changing hourly, one-way or multi-stop pricing.
- Admin page changes beyond the trip-type label.
