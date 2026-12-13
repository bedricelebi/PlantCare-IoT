# Live Supabase and ESP32 deployment packet

**Historical preparation packet. The project is now configured and its deployed objects have been inspected without rerunning migrations. See [Current live verification](LIVE_VERIFICATION.md) for actual results and the simulation/physical-device distinction.**

**Status: prepared, awaiting your migration approval. No migration has been executed in this preparation pass, including in a disposable database.** Project credentials have not been supplied. The approved design and default demo remain available.

## File to approve

Review `supabase/migrations/202612130001_harden_contract.sql`. It is now a **self-contained transaction** for a new Supabase project or an existing installation matching the supplied schema. It creates missing contract tables and applies the security changes before commit. The original root `supabase_schema.sql` remains unchanged as the source document; do not run that original file before or after this prepared migration on the new project.

`supabase/approval-manifest.json` records the exact SHA-256 of the prepared SQL, the original schema fingerprint, and its pending approval status. Any migration edit changes the file requiring approval. The preparation script parses SQL and PL/pgSQL without connecting to PostgreSQL:

```powershell
python -m pip install pglast
python scripts/review_migration.py
```

Static parsing checks syntax, the transaction boundary, contract table/column preservation, firmware argument signatures, and function creation before privilege changes. It does **not** prove runtime privileges, catalog resolution, RLS isolation, publication behavior, or hardware interoperability. Those checks remain pending approval and a configured project. The earlier local PostgreSQL result recorded in QA applies to the previous draft, not this new self-contained revision.

## Migration scope and compatibility

| Area | Prepared behavior |
|---|---|
| Contract | Same four tables, column names, UUID device IDs, documented defaults, historical timestamps, and firmware RPC signatures |
| Fresh installation | Creates the supplied tables/indexes and resolves pgcrypto in public/extensions; applies changes atomically |
| Existing data | Retains records and device secrets; no device/account seeds or automatic credential rotation |
| RLS | Replaces policies only on the four PlantCare tables with owner-only read/settings update rules; adds explicit owner checks and owner index |
| Device columns | Authenticated users read named telemetry/identity columns and rename plants/devices; cannot read secrets, forge telemetry, move ownership, insert devices, or delete records |
| Old grants | Removes broad table and pre-existing column grants, and denies client sequence access before granting the safe surface |
| Firmware RPCs | Remain callable with public anon credentials plus the per-device secret, with pinned empty search paths and explicit grants |
| Settings | Server-owned timestamps, compare-and-swap support, exact pump increments, interlocks, threshold/calibration validation, fresh telemetry checks, reservoir/fault/cutoff guards |
| Timer renewal | Renewing a timestamp with requested outputs still on is checked as an activation; stale flags cannot bypass the online/fault checks |
| Safe shutdown | Pure OFF payloads do not renew another active climate output; older clients' OFF timestamps are normalized accordingly |
| Ingestion | Bounded object/array payloads; invalid numeric sensor sentinels become NULL while fault telemetry remains available |
| Realtime | Publishes devices/events; refreshes only those publication members, preserves unrelated members, and keeps replica identity at primary-key defaults |

The migration intentionally replaces existing custom policies on the four contract tables and restricts CREATE in the public schema. If this new project is repurposed from another application, review those changes before approval. An incompatible existing table or an all-tables Realtime publication causes deployment to fail rather than silently weaken security. Lock acquisition is limited to five seconds; statements are limited to thirty seconds. An error rolls back the transaction.

## Environment files

Copy `config/supabase.example.json` to ignored `config/supabase.json` when the URL and **public publishable key** arrive:

```json
{
  "APP_MODE": "live",
  "SUPABASE_URL": "https://YOUR_PROJECT_REF.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_YOUR_PUBLIC_KEY"
}
```

For a deployed web app, optionally add `SUPABASE_AUTH_REDIRECT_URL` with its exact HTTPS app URL, including any deployment subpath. Local development may use `http://localhost:5180/`. Without an override the web app preserves its current path and removes query/fragment auth data. Android/iOS use `io.plantcare://auth`.

```powershell
# Approved demo, isolated even when another config file contains cloud values:
flutter run -d chrome --dart-define=APP_MODE=demo

# Live launch after approved backend setup and public configuration:
flutter run -d chrome --web-port 5180 --dart-define-from-file=config/supabase.json
```

`APP_MODE=auto` is the existing default: no credentials starts demo; supplied credentials request live mode. Explicit `live` fails closed if configuration is missing/invalid. Invalid credentials never silently substitute demo telemetry. Secret/service-role keys and credential-bearing URLs are rejected. Public client keys are visible in the app binary; device secrets never belong in these files.

VS Code has separate Demo and Live launch profiles. No launch command applies SQL. Private JSON files and private firmware headers are ignored by Git.

## Authentication preparation

- Email/password sign-up, confirmation, sign-in, reset, and sign-out use Supabase Auth. PKCE and token refresh are enabled through the SDK.
- In Supabase Auth URL Configuration, set the production Site URL and allow the exact web redirect plus `http://localhost:5180/` for development and `io.plantcare://auth` for native apps. Enable email confirmation and configure SMTP/password policies for deployment. Never put a database password or service key into Flutter.
- Web persistence uses the SDK's browser storage and requires an HTTPS deployment. It is not presented as an encrypted vault; protect the app origin and scripts. Native sessions and PKCE verifiers use project-scoped platform secure storage. Android backup is disabled; iOS keychain entitlements are registered for all app build configurations.
- Sign-out and account identity changes clear cached devices, readings, events, commands, and subscriptions. Results from an earlier identity are discarded using generation checks. Token refresh for the same user preserves the current workspace. Expired sessions block hardware requests.
- Native storage tests use the plugin's mock platform. Physical Android/iOS storage and callback verification remain acceptance steps; iOS needs macOS/Xcode and signing.

## Realtime and communication preparation

The application subscribes after authentication and device selection. Devices use UPDATE events with `select: ['id']`; events use INSERT with `select: ['id', 'device_id']`. Callbacks re-fetch explicitly projected records over the owner-scoped Data API. Sensitive device columns are neither requested nor authorized. The client avoids DELETE subscriptions, whose RLS behavior differs from inserts/updates. Stale subscriptions cannot replace a newer selected device's connection state.

Five-second polling remains a fallback; historical readings refresh each minute with 500-row pagination. Settings writes remain conditional on both the previous `updated_at` and `manual_pump_req_id`. Zero-row updates are conflicts. Actuator badges and plant effects still require actual telemetry; writing a command does not confirm activation. No cloud-independent hardware safety logic is moved out of the ESP32.

## After your approval

These are prepared steps, **not executed actions**:

1. Confirm the project identity and the approved SQL fingerprint. Run the approved migration as the project administrator in SQL Editor. Inspect the resulting grants/RLS/publication with `supabase/inspect_contract.sql`.
2. Configure Auth redirects, then create/confirm the owner account. Review and fill `supabase/provision_device.sql.example` with that account UUID and the device UUID. Provisioning is separate from the schema migration and contains no hardcoded shared test secret.
3. Copy the administrator-retrieved per-device secret directly into private firmware configuration. Use `firmware/plantcare_config.example.h` as a constant-name reference; do not replace the teammate's sensor/control logic or publish configured secrets in public Wokwi source.
4. The existing firmware uses a legacy anon JWT in Bearer headers. Obtain that public legacy key for firmware; do not substitute a new opaque publishable key into a JWT header without a firmware change. The Flutter app supports the provided publishable key.
5. Enable firmware cloud integration only after setup. Verify the first authenticated heartbeat, owner isolation, actual Realtime payload confidentiality, original historical timestamps, and the four actuator scenarios in `SETUP.md`.

The contract has no per-command acknowledgement ID, and event ingestion has no deduplication key. Confirmation remains timestamp/state based; only sensor-reading ingestion is idempotent. Resolving those protocol limits would require an agreed firmware revision and is not silently added here.

## Approval boundary and validation

No Supabase connection, account creation, email, hardware activation, database reset, or SQL migration was performed during preparation. Mocked tests exercise requests and Auth transitions without external network access. The SQL execution harness now refuses to run by default; its explicit local execution flag must only be used after you approve SQL execution. Do not run `supabase db push`, SQL Editor deployment, provisioning, or that execution harness before approval.

Primary references: [Supabase API key types](https://supabase.com/docs/guides/getting-started/api-keys), [column privileges](https://supabase.com/docs/guides/database/postgres/column-level-security), [Realtime projections and RLS](https://supabase.com/docs/guides/realtime/postgres-changes), [native Auth redirects](https://supabase.com/docs/guides/auth/native-mobile-deep-linking), [native secure storage setup](https://pub.dev/packages/flutter_secure_storage).
