# Mātali on matali.in, plus a review login

| | |
|---|---|
| Slug | `matali-domain` |
| Status | implemented (approved: owner brief, 2026-11-27) |
| Components | server · user_app · driver_app · download page · Caddy on the box |
| Risk flags | none (auth: a fixed code for one configured number; see Risk) |
| Versions | ships in the unreleased user_app `1.7.0+10` / driver_app `1.7.0+9`; no extra bump |

## Goal

- The brand moved to Mātali (27 Nov 2026), and the owner bought matali.in. Move the web addresses there.
- PhonePe's app review asked for a test login (support chat, 21 Nov). Prod logins need an SMS code sent to a real phone.

## User stories

- As a customer, the app's download, Terms and Privacy links open matali.in.
- As a 1.6.0 user, every old link (apps.mojud.life, api.mojud.life) keeps working.
- As a PhonePe reviewer, I sign in to Mātali with a number and code the owner gives me, without an SMS.

## Contract

### Web addresses

| Address | Serves |
|---|---|
| `matali.in` | the download page, from `/var/www/mojud-apps` (was apps.mojud.life) |
| `matali.in/terms`, `/privacy` | the Mātali page once its draft has no `[[placeholders]]`; until then a redirect page to `mojud.life/terms.html` / `privacy.html` |
| `matali.in/refunds`, `/contact` | redirect pages to `mojud.life/refunds.html` / `contact.html` (MOJUD is the business) |
| `www.matali.in`, `apps.mojud.life` | 301 to `https://matali.in{uri}` |
| `api.matali.in` | the API, the same Caddy site as `api.mojud.life` |
| `api.mojud.life` | unchanged: 1.6.0 apps and the PhonePe webhook use it |

- Apps: `defaultDownloadUrl` = `https://matali.in`; Terms = `https://matali.in/terms`, Privacy = `https://matali.in/privacy`.
- Server: `DefaultAppDownloadURL` = `https://matali.in`. The rollout also sets `APP_DOWNLOAD_URL=https://matali.in` on the box.
- Builds: `scripts/build-*-apk.sh` take the API host from `API_DOMAIN` (env, then `server/.env.prod`), else `DOMAIN`. 1.7.0 is built with `API_DOMAIN=api.matali.in`.
- Not moved: the DigiLocker return page (KYC, set in the box env, works on either host), the PhonePe webhook, `team@mojud.life`, the uptime check (switch it once api.matali.in is live).

### Review login

- Env `REVIEW_LOGIN_PHONE` (`+91` and 10 digits) and `REVIEW_LOGIN_OTP` (6 digits). Both set = on; both unset = off; anything else fails the boot.
- 3 Dec 2026: the code may be `123456` (the owner's choice: it's what PhonePe's reviewers expect). Turned on by `docs/features/review-login-rollout.sh`.
- Customer app only (`/auth/otp…`). The driver app's login is unchanged.
- For that number: `POST /auth/otp` and `/auth/otp/resend` send no SMS (202 as usual); `POST /auth/otp/verify` accepts only `REVIEW_LOGIN_OTP`. Every other number is unchanged.
- The usual limits still apply to it: wrong codes count, too many kill the code, and new codes are capped per hour.
- No route or JSON change.

### Error codes

- None new. A wrong review code is the usual 401 `invalid_otp`.

## Migration

- None.

## Push notifications

- None.

## Screens

- None new. Links change (above).

## Acceptance tests

- Server, `internal/service/auth_service_test.go`:
  - `TestReviewLogin_NoSMSForReviewNumber`: request and resend for the review number reach no provider.
  - `TestReviewLogin_AcceptsOnlyTheReviewCode`: the review code logs in; a wrong one is `ErrInvalidOTP`, counts a failure and never reaches the provider.
  - `TestReviewLogin_OtherNumbersUnchanged`: another number still uses the provider, and the review code doesn't work for it.
- Server, `internal/config/config_test.go`:
  - `TestLoadReviewLogin`: unset = off; both set = on; only one set, a bad number or a bad code = error; `123456` is allowed.
- Server, `internal/config/config_test.go` `TestLoadApps`: the default download URL is `https://matali.in`.
- Apps: consent and update-gate tests use the matali.in links.
- Rollout smoke: matali.in 200, api.matali.in/readyz 200, apps.mojud.life and www.matali.in 301 to matali.in, api.mojud.life/readyz 200, review number: request 202 + verify 200.

## Risk

- Auth: anyone who learns the review number and code can use that one account. With code `123456` the number is the only secret. Mitigation: the number is given only to the reviewer and kept in `~/Documents/MOJUD_Keys`, never in the repo; the usual wrong-code and hourly caps; unset both vars to turn it off after the review.
- The account can book real rides and pay real money like any customer.
- Caddy on the box also serves other sites. The rollout edits only the API and apps blocks, backs up the file, validates it and restores it if validation fails.
- New HTTPS certificates need matali.in, www and api to point at the box first. The rollout checks DNS before touching Caddy.
- Payments and KYC code: not touched.

## Rollout

- `docs/features/matali-domain-rollout.sh`, run by the owner after DNS and push.
