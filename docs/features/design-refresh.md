# Design refresh — "heavy / simple"

| | |
|---|---|
| Slug | `design-refresh` |
| Status | implemented (2026-12-03) — approved by owner brief the same day; open picks listed at the end |
| Components | user_app · driver_app · shared (no server change) |
| Risk flags | KYC — UI only: the date-of-birth input on the driver's photo + name step (see Risk) |
| Versions | user_app `1.8.0+12` → `1.9.0+13` · driver_app `1.8.0+10` → `1.9.0+11` |

## Goal

- Owner brief (3 Dec 2026): "go heavy/simple on design … design speaks for
  itself … not look AI slop"; fix design issues found; a modern opening
  (brand logo + name, then a video screen); a new logo; date of birth must be
  typeable.
- Both apps look like one deliberate product, in English and Hindi.

## Scope

| # | Item | Where |
|---|---|---|
| 1 | New logo: a heavy M under a bar (the macron of the ā) + caps wordmark, drawn in code, navy + signal blue | `shared/lib/src/brand/`, `logo/`, launcher icons, notification icon, `scripts/gen-brand-assets.sh` |
| 2 | Branded opening: native launch screen (logo + name) → Flutter launch screen, both apps | `android/app/src/main/res/**`, `shared/lib/src/brand/` |
| 3 | Intro screen: full-bleed looping film behind the name, one line, one button | `shared/lib/src/intro/`, both apps' signed-out root |
| 4 | Design language: one typeface for English + Hindi (bundled, no network fetch), fewer sizes, flat surfaces, one accent | `shared/lib/src/theme/skyline/` |
| 5 | Screen fixes: tinted icon boxes → plain icons; Home steps numbered; sign-in hero card and driver taxi-icon landing removed; older driver screens share the app's corner radius | both apps' `lib/features/**` |
| 6 | Date of birth typed as `DD/MM/YYYY` (calendar still offered) | `shared/lib/src/widgets/sarthi_date_field.dart`, both apps |

Not in scope: flows, tabs, product rules, server, the download page's layout.
Existing animations and sections stay.

## User stories

- As a customer or driver, I see the Mātali name and mark the moment the app
  opens, so I know what I opened.
- As a signed-out visitor, I see what Mātali is in one screen and one tap
  takes me to sign-up.
- As anyone entering a date of birth, I can type it.
- As a Hindi reader, the app is set in a typeface drawn for Hindi, at the
  same weight as the English.

## Contract

- Routes, JSON, error codes: None.

## Migration

- None.

## Push notifications

- None. (The status-bar icon `ic_stat_sarthi` is redrawn from the new mark.)

## App screens

### Both apps

| Screen | Entry | States |
|---|---|---|
| Native launch | process start | Android 12+: mark centred + wordmark at the bottom on navy · older: lockup centred on navy |
| Launch (Flutter) | first frame, until the saved session is read and a short minimum has passed | animated · reduce-motion (static) |
| Intro | signed out | film playing · poster (film not ready / failed / reduce-motion) · English / Hindi |
| Date of birth field | sign-up (customer), photo + name step (driver) | empty · typing · impossible date · rejected by rule (age) · read-only (driver, after Aadhaar) |

### user_app

- Signed-out root: Intro → "Get started" → phone step (back returns to Intro).

### driver_app

- Signed-out root: Intro (replaces the taxi-icon landing) → "Start driving" → phone step.
- Session loading / KYC restoring: the launch screen, not a bare spinner.

## Acceptance tests

- shared · `test/sarthi_date_field_test.dart` (22) — formatter (digits → `DD/MM/YYYY`, separators, padding, backspace, caret), parse/format, widget (typed date reported, impossible date message, parent error, calendar pick, read-only).
- shared · `test/brand_test.dart` (19) — mark and wordmark proportions and screen-reader names; lockup; launch (opens on the mark, unfolds, waits for ready, keeps its minimum, blocks taps, Saathi, reduce-motion); intro (words, button, callback, button at the foot, no overflow, poster when no player); every text style on the bundled family; flat cards.
- user_app · `test/language/language_test.dart` — signed-out root is the intro in the phone's language; "Get started" opens sign-in and back returns.
- user_app · `test/l10n/hindi_account_test.dart` — date of birth typed on the profile step; impossible date and under-18 messages.
- driver_app · `test/l10n/hindi_layout_test.dart` — date of birth typed on the photo + name step; impossible, under-18 and over-80 dates turned away.
- driver_app · `test/home/kyc_gate_test.dart`, `test/language/language_test.dart` — signed-out root is the intro.
- Gates (2026-12-04, on `main` at 47c4fe2): `flutter analyze` clean ×3; tests shared 41, user_app 548, driver_app 336, all passing.
- **Not done:** emulator / phone run — native launch hand-over, film playback, bold weights from the variable font on a real device.

## Ordering

- Built first on top of the pay-as-you-go work, then moved onto `main` without it; the two touch 17 files in common and apply together without conflict.
- Pay-as-you-go was also numbered 1.9.0 while uncommitted: whichever lands second takes the next version (1.10.0, build numbers +1).
- The screenshot tool used to review these screens (`test/screenshots/`, opt-in) captures pay-as-you-go screens too, so it lands after that feature.

## Risk

- KYC: `driver_app/lib/features/documents/view/photo_and_name_step.dart` — only the date input widget changes (typed instead of calendar-only) plus the same 18–80 age bounds the calendar enforced, now checked on submit. No change to what is sent, to the repository, or to the server. **HUMAN REVIEW REQUIRED** on that file.
- PAYMENTS: not touched.
- New dependency: `video_player` (flutter.dev) for the intro film.
- The typeface change moves text metrics. Anek Latin is re-em'd (`shared/fonts/README.md`) so sizes and line boxes stay as laid out; Hindi layout tests pass at 320 and 360 dp.
- APK size: + 1.1 MB fonts, + 1.7 MB film and poster, + the video plugin; the runtime font download is gone.
- Launcher icon changes with the logo: people see a new icon after updating.

## Rollout

- Apps only; no server deploy, no migration.
- Owner: review diff → commit → build APKs → `scripts/publish-apps.sh` (prod).
- The download page takes its icons from the apps' launcher icons at publish; its header mark is updated in the template.

## Open picks (mine, unconfirmed)

- Logo: concept 1 of 4 ("Headline M"). The other three are drawn and can be swapped in: geometry lives in `shared/lib/src/brand/matali_logo.dart` and `logo/`.
- Typeface: Anek Latin + Anek Devanagari (SIL OFL), replacing Plus Jakarta Sans.
- Launch and intro are navy (dark) while the rest of the app stays light.
- The intro film is generated artwork (a night road); real footage can replace the file later without code changes.
- Launch screen shows for at least 1.5 s.
- Driver intro headline: "Drive with Mātali."
- Driver app icon: blue tile, navy bar (customer: navy tile, blue bar).
