# Live verification record — 13 December 2026

Project: **PLANTCARE**, `aejwolodpbdzzxczgydp` (eu-west-1).

## Completed

- Supabase CLI 3.6.0 installed with an exact version and lockfile. Administrative access authorized by the owner and verified against this project. All operations explicitly name its reference.
- Inspected the deployed database through read-only queries. The four tables, 116 effective role/column privilege combinations, six owner policies, constraints, publication and settings guard were audited. The three RPC bodies and guard body exactly match the reviewed migration after CRLF normalization. `scripts/verify_live_catalog.py` passed 154 assertions.
- The existing confirmed account owns device `00000000-0000-0000-0000-000000000001`. Provisioned automation settings initially matched the full agreed defaults. No owner change, device reprovisioning or secret rotation was needed.
- There is no `supabase_migrations.schema_migrations` table: deployment was inspected by comparing actual objects, rather than claiming a CLI migration-history entry. No migration, destructive SQL, history repair, or reset has been run in this integration pass.
- Public Flutter configuration and private device configuration retrieved without printing credentials. Private configuration files have inheritance removed and access granted only to the current Windows user. Device secrets and administrative keys are absent from Flutter configuration.
- Auth development redirect allowlist configured for the local live preview, debug Chrome and native callback. Email confirmation retained. Minimum new-password length is now 12. Other undeclared remote settings were preserved; a subsequent diff showed zero declared changes.
- Direct PostgreSQL SSL enforcement was enabled through the supported platform configuration API. Readback confirmed `currentConfig.database=true` and `appliedSuccessfully=true`. Real ESP32 heartbeats continued with HTTP 200 afterward. No database migration or data operation was used for this setting.
- Live Flutter release and live debug APK built. The release is served separately at `http://127.0.0.1:4174`; approved demo stays at `http://127.0.0.1:4173`. Existing owner signed in using an admin-generated one-time test session. No email was sent, no existing password was changed, and no registered account was replaced. Web callbacks derive the current origin so debug/release PKCE verifiers remain in the matching browser storage.
- `scripts/verify_live.cjs` passed 28 real API/Auth/Realtime assertions, including anonymous denial on every table, secret/telemetry/ownership column protection, trigger rejection of unsafe values, compare-and-swap conflict, wrong-secret rejection on every RPC, valid empty ingestion, and actual UPDATE/INSERT delivery with identifier-only projections.
- A dedicated Auth security fixture with an invalid-domain email was created for genuine cross-user RLS and Realtime tests. It owns no device. Its sessions were revoked and the fixture was banned after verification, preserving records. Existing users were untouched.
- The tests exposed the socket-join/replication-readiness race. Flutter now opts into replication-ready notifications and reports connection success only after that signal. Polling remains available.
- Actual Chrome release rendering passed on all five live pages at 1440×1000 and 390×844, including lower content, reduced motion and Overview revisits. Captured runtime errors were empty. Screenshots are under `build/integration/screens`.
- Flutter analysis and 57 tests passed after the live-readiness changes. A real screenshot exposed descending live history: the Dart SDK defaults to descending order. History now explicitly requests ascending timestamps, and a 501-sample transport test covers chronological pagination. Actual Chrome requests were inspected (`recorded_at.asc.nullslast`), and the corrected chart was visually verified. The rendering script now reloads the served build before screenshots instead of retaining an older hash-route document in memory.
- The owner session refreshed automatically in the live browser without changing identity or losing the workspace. No password or email action was required.
- Web and Android artifacts were scanned for the actual device secret, loopback token and administrative keys: none were present. Temporary administrative key material was removed from disk; maintenance scripts now retrieve administrative API keys into process memory only. Active private device/session files retain user-only Windows ACLs.

## Firmware work and evidence

Nine public Wokwi source/diagram/library files were exported through read-only editor tabs. `firmware/upstream/import-manifest.json` records their hashes; the sketch SHA-256 is `4d25c6d3dbdd60c911a2203496beff2775fb95763968a0fbea32aebe4b54a529`. The original public project has never been edited or saved.

`scripts/prepare_firmware.py` produces an ignored local build; `--direct-tls` produces a separate physical-device profile in `firmware/hardware`. Ten sensor, relay, physics, automation and safety routines were compared exactly with the teammate's source and remain unchanged. Configuration, cloud transport/settings application and the cloud service call are adapted. Historical logging now captures invalid readings as NaN/null at sampling time, instead of saving the last healthy value during a fault. Cloud communication preserves the existing table/RPC contract and legacy anon JWT plus per-device secret.

The physical-device profile uses direct verified HTTPS with Google's published GTS Root R4 (SHA-256 `349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d`, valid until June 2036). Its trust chain was independently checked against the actual project endpoint. No `setInsecure` call exists in either derived profile. Both profiles compile with pinned PlatformIO espressif32 8.0.0 / Arduino 3.3.12 and pinned sensor libraries. Physical-device runtime TLS remains unverified.

The simulator could not reliably complete native certificate arithmetic before remote handshake limits, on either the newest Arduino 4 core or the maintained 3.3 core. It therefore uses Wokwi's bundled private IoT network to reach `http://host.wokwi.internal:4149`. This is an explicitly local development transport: the Python gateway binds only `127.0.0.1`, requires a private random token and the matching device identity/secret, rejects browser origins, exposes only the three fixed RPC paths, and verifies certificate/hostname on every external HTTPS connection to this project. No administrative key is available to the gateway. Cleartext device traffic stays inside the local simulator/loopback path; the public Wokwi gateway is not used. Four gateway access-control probes passed. Firmware binaries/configuration never entered the original public project.

Network work runs in a separate task with idle priority and connection reuse, keeping control-loop safety checks independent of DNS/TLS delays. An initial watchdog starvation issue was fixed while retaining watchdog protection. Initial pump counters establish a baseline instead of replaying historical pulses. Climate expiry uses the server command timestamp instead of renewing stale flags each heartbeat. Successful authenticated responses correct simulator UTC drift without changing monotonic safety timers. Invalid live telemetry is omitted, and invalid historical values serialize to NULL.

The activated community license is accessible to the installed VS Code extension. All three original custom chips compile locally. The simulator initializes I2C devices at 0x23/0x27/0x76, joins private Wi-Fi and exchanges real data with Supabase. Verified results:

| Scenario | Result |
|---|---|
| Browser controls | 8 checks passed: actual telemetry, mode acknowledgement, watering start/completion, cooldown, LED, fan/heater exclusion, heater and safe shutdown |
| Pump timing | 3024 ms and 3027 ms on the ESP32 monotonic clock |
| Water and Wi-Fi switches | 5 checks passed: empty-tank denial, offline UI/commands, reconnection, two buffered samples retaining original timestamps, duplicate replay and actual history/CSV |
| Heater cutoff | 3 checks passed: device shutdown above 35°C despite manual request, server renewal denial, baseline restoration |
| Reboot and ADC fault | 5 checks passed: no historical pump replay, fault/null live telemetry, server command denial, NULL history during fault and recovery |

Reports and serial evidence are in `build/integration`; `final-report.json` records eleven successful verification stages and the read-only final state. Accelerated logging was used only for the buffering/fault scenarios and was restored to the normal ten-minute period. Fault controls were restored. The verified final state is online, automatic, reservoir full, no sensor fault, manual LED/fan/heater requests off and all outputs off. The pump request counter/history are retained, the upload queue is empty, and real history/events remain available.

## Advisor findings and remaining limits

The seven security warnings comprise six intentional public/authenticated SECURITY DEFINER firmware RPC exposure warnings and disabled leaked-password protection. Device RPCs deliberately use per-device authentication, pinned search paths, bounds checking and narrow grants; removing those entrypoints would break the agreed firmware contract. Breached-password checking requires a paid Supabase plan; no paid upgrade was made. Two finite-value constraints remain `NOT VALID` for legacy-row compatibility as designed, while enforcing new writes.

Physical ESP32 direct-TLS execution, physical Android/iOS callbacks/storage, iOS compilation, production HTTPS origin and SMTP remain acceptance work. A full ten-minute climate soak and 72-hour outage soak were not run; their durations are preserved, and short real outage/recovery plus fault scenarios were exercised. No API probe is represented as an ESP32 sensor reading. API verification appends clearly labeled `integration_check` events and performs a same-name device update to test Realtime; it does not invent sensor telemetry or delete test records.
