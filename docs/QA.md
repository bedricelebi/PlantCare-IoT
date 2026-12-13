# Verification and remaining acceptance work

For the current authorized live project, real API/security checks and local Wokwi results, see [Live verification](LIVE_VERIFICATION.md). The preparation results below are retained as historical evidence; they do not mean the configured project is still awaiting credentials.

## Recorded Windows verification — 13 December 2026

| Check | Result |
|---|---|
| Dart formatting | 26 files checked; no formatting changes required |
| `flutter analyze` | No issues found |
| `flutter test` | 57 tests passed, including chronological live-history pagination and client/Auth preparation tests |
| Earlier local PostgreSQL security/contract suite | 19 checks passed on the earlier draft; revised migration has NOT been executed pending approval |
| Chrome debug interactions and debug/release rendering | Passed; no collected runtime errors; all five pages visually inspected |
| `flutter build web --release` | Built `build/web`; WebAssembly dry-run compilation also passed |
| `flutter build apk --debug` | Built `build/app/outputs/flutter-apk/app-debug.apk` |
| Live Supabase + Wokwi | Real API/RLS/Realtime, browser actuator round trips, cutoff, buffering/history checks passed; private local simulation uses the TLS gateway; see current record |
| iOS build / physical device tests | Not run; requires macOS/Xcode |

The APK uses debug signing and is for development/testing. The web server for local review is `http://127.0.0.1:4173`. Screenshots, including light/dark desktop and all five mobile screens, are in `build/qa`.

The blank-Overview follow-up is documented in [Rendering fix](RENDERING_FIX.md). The actual debug Chrome application was visually inspected on all five pages at desktop/mobile sizes, with DevTools runtime capture and content-pixel assertions. New regressions cover disabled animations, bounded nested navigators, loading/error/empty retry, desktop scrollbar hover, device-name consistency, and demo climate expiry.

## Automated coverage

Live integration preparation adds mocked transport/Auth tests and public-configuration/native-storage isolation tests. SQL/PLpgSQL parsing is offline through `scripts/review_migration.py`; it validates the pending migration without applying it. Database execution tests must not run until approval. No live Supabase/ESP32 success is claimed before credentials, approval, and acceptance testing.

The current preparation pass passed 56 Flutter tests, static analysis, release web compilation and the debug APK build. Offline migration review parsed 55 statements and 8 procedural definitions and recorded the approval fingerprint. The rebuilt release application passed actual installed-Chrome interactions for watering, climate interlocks, output shutdown, plant gestures, CSV export, editing, and activity filtering. Desktop and mobile Overview screenshots were inspected again; captured browser runtime errors were empty (`build/qa/browser-errors.json`). The approved layout was preserved. Database privileges, live Auth callbacks, Realtime confidentiality, and the physical firmware remain pending acceptance after approval.

- Unit tests: strict 20-second online threshold, null/non-finite values, all four actuator safety guards, reservoir/fault blocks, cooldown boundary, manual mode acknowledgement, fan/heater exclusion, daily lighting cap, cutoff, and unsafe threshold/calibration relationships.
- Controller tests: a successful settings write remains pending, fresh telemetry confirms the output, short pump pulses can be acknowledged by later events without inventing an active state, rejection events, and failed optimistic writes.
- Responsive widget tests: five screens at 360×800, 390×844, 800×1024, 1280×600, 1366×768, and 1440×1000 using the bundled font; dark appearance; simulated pump acknowledgement, three-second completion, and cooldown. Overflow and framework errors fail the checks.
- Earlier-draft PostgreSQL role tests: unmodified supplied schema, repeatable hardening migration, pgcrypto, anon denial, wrong device secret, firmware RPC calls, historical deduplication, owner isolation, protected secret/telemetry/ownership, allowed renaming, settings interlocks, server timestamps, offline activation, and heater safety cutoff. These results do not validate the current pending migration.
- Browser interaction check: release build in installed Chrome; watering lifecycle/cooldown, invalid threshold rejection, manual mode acknowledgement, LED/fan control and heater exclusion, theme switching, seven-day CSV clipboard export, desktop/mobile screenshots and all five routes; page and console errors collected under `build/qa`.

See `SETUP.md` for reproducible commands. Local checks do not establish live Supabase/Wokwi integration or device-level electrical/thermal behavior.

## R10 university usability session

Recruit ten volunteers. On a configured device, ask each participant to find soil moisture, temperature, and light, determine whether the reservoir needs water, request a safe watering pulse, and locate the automation thresholds. Record completion time, success, errors, and a short comment. The documented target is at least eight of ten completing the agreed task within sixty seconds. No participant results are fabricated or claimed by the application.

## Release acceptance

Live cloud/wiring tests, mobile network loss/resume, sign-in and reset callbacks, Realtime column confidentiality, Android device testing and release signing, and iOS compilation/device testing remain deployment acceptance steps. Perform the live checklist in `SETUP.md` once project credentials and the running firmware are available.
