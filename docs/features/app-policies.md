# Policies in the customer app

| | |
|---|---|
| Slug | `app-policies` |
| Status | implemented (approved: owner brief, 2026-11-27) |
| Components | user_app |
| Risk flags | none |
| Versions | user_app `1.7.0+10` → `1.7.1+11` |

## Goal

- PhonePe's package-change review (ticket #54647, 27 Nov 2026) needs the policies and the business name (MOJUD) in the app.
- Today Terms and Privacy show only on the sign-up checkbox, and the app never names MOJUD.

## User stories

- As a customer, I can open the Terms, Privacy, Refunds and cancellation, and Contact pages from my Account tab.
- As a PhonePe reviewer, I can see that Mātali is run by MOJUD, and which version I'm running.

## Contract

### Routes

- None. No server change.

### Links

| Row | Opens (external browser) |
|---|---|
| Terms of service | `https://matali.in/terms` |
| Privacy policy | `https://matali.in/privacy` |
| Refunds and cancellation | `https://matali.in/refunds` |
| Contact us | `https://matali.in/contact` |

- matali.in forwards these to MOJUD's pages on mojud.life (`scripts/publish-apps.sh`).

### Build

- `scripts/build-user-app-apk.sh` also passes `--dart-define=APP_VERSION=<x.y.z>` from pubspec; `AppBuild.version` reads it ('' in debug).

## Screens

- Account tab (`ProfileScreen`): a "Policies" card after the language switch, before Log out:
  - the four rows above, each with an icon and a chevron;
  - under the card: "Mātali is run by MOJUD", then "Version 1.7.1 (11)" (version line hidden when `AppBuild.version` is empty).
- English and Hindi.

## Migration

- None.

## Push notifications

- None.

## Acceptance tests

- `test/profile/policies_section_test.dart`:
  - `lists the four policies and the business name`
  - `each row opens its matali.in page`
  - `shows the version when the build has one, and hides it otherwise`
- `test/profile/profile_screen_test.dart`:
  - `the Account tab shows the policies`
- `test/l10n/hindi_account_test.dart`: the Account tab test also finds the Hindi policies heading and still fits at 360 dp.

## Risk

- None: links and text only. Payments and KYC code not touched.

## Rollout

- Build the user_app APK, `scripts/publish-apps.sh` (the driver app stays 1.7.0). No server deploy.
