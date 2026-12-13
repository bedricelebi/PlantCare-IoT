# PlantCare — development and live integration

Badri Chalabi · Team 24 · Software Engineering · Istanbul Atlas University

## Run on Windows

The checked-in application runs with an isolated, clearly labeled simulated device when no cloud configuration is supplied. Demo controls have delayed device responses, a three-second pump pulse, a sixty-second cooldown, and a ten-minute climate timer. Demo data never reaches Supabase.

```powershell
cd C:\Users\user\Desktop\PLANTCARE
flutter pub get
flutter run -d chrome
```

For a live project, copy `config/supabase.example.json` to `config/supabase.json` and replace its two values. That local file is ignored by Git.

```powershell
flutter run -d chrome --dart-define-from-file=config/supabase.json
flutter run -d <ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.json
flutter build web --release --dart-define-from-file=config/supabase.json
flutter build apk --debug --dart-define-from-file=config/supabase.json
```

The app accepts `SUPABASE_PUBLISHABLE_KEY` or the legacy `SUPABASE_ANON_KEY`. Both are public client credentials. It rejects secret keys and JWTs whose role is not `anon`. Partial or invalid configuration fails closed on the connection screen instead of silently starting demo mode. Build-time values are visible in client binaries; never place a service-role key or device secret there.

## Prepare Supabase

**Migration execution is awaiting your approval.** Review the full [live deployment packet](LIVE_DEPLOYMENT.md) and exact SQL fingerprint before deployment. Nothing in application startup applies a migration.

1. Create a Supabase project. Preserve the original root `supabase_schema.sql` as the hardware team's source document. Do not run it separately on the new project.
2. After approval, apply `supabase/migrations/202612130001_harden_contract.sql` once as a complete transaction. The prepared revision includes the source tables and security setup, supports a fresh project, and preserves existing contract data. Do not run the original baseline afterward because it would replace hardened functions.
3. Configure email/password Authentication. Set the Site URL to your deployed web origin. Allow your local web origin and `io.plantcare://auth` under Auth → URL Configuration → Redirect URLs. For a stable local origin use `flutter run -d chrome --web-port 5180 ...` and allow `http://localhost:5180`. Native Android/iOS callback schemes are already registered.
4. Create or sign up an account, confirm the email if enabled, and copy the user's UUID from Authentication → Users.
5. As an administrator in SQL Editor, use the transaction below with that UUID. Ordinary app users intentionally cannot provision devices or initialize settings.

```sql
begin;
with new_device as (
  insert into public.devices (owner_id, name, plant_name)
  values ('REPLACE_WITH_AUTH_USER_UUID'::uuid,
          'Living room · ESP32', 'Monstera deliciosa')
  returning id
)
insert into public.device_settings (device_id)
select id from new_device;
commit;

-- Administrator only: copy the result directly to the private firmware config.
select id, device_secret from public.devices
where owner_id = 'REPLACE_WITH_AUTH_USER_UUID'::uuid;
```

6. Under Project Settings → API keys, copy the project URL and public publishable key to your ignored application configuration. The ESP32 firmware expects its existing **legacy anon JWT** (`SUPABASE_ANON`) where it uses a Bearer header. Do not assume a new `sb_publishable_...` key can be substituted into that firmware header. The Flutter app supports both formats; use the same project for both clients.
7. Verify that `devices` and `device_events` belong to the `supabase_realtime` publication. They are enabled by the baseline schema. Neither `sensor_readings` nor `device_settings` needs publication changes: history refreshes each minute and settings refresh every five seconds.

## Connect the ESP32

Hardware simulation: <https://wokwi.com/projects/483279631780060161>

The report explicitly states that the delivered firmware has cloud integration disabled. In the firmware configuration set:

```cpp
#define SUPABASE_ENABLED true
const char* SUPABASE_URL = "https://YOUR_PROJECT_REF.supabase.co";
const char* SUPABASE_ANON = "YOUR_LEGACY_PUBLIC_ANON_JWT";
const char* DEVICE_ID = "YOUR_PROVISIONED_DEVICE_UUID";
const char* DEVICE_SECRET = "YOUR_RANDOM_PER_DEVICE_SECRET";
```

The three existing RPC names, parameters, response format, table names, and actuator fields remain unchanged. Never use the `service_role` key. The device secret grants write access to that device through the RPCs; keep configured firmware private. A public Wokwi sketch containing a live device secret exposes that credential. For a public university demonstration use an isolated test project/device, and rotate its secret before reusing it elsewhere.

## Verify the live connection

These steps require the real Supabase project and are not replaced by local demo tests:

1. Sign in as the assigned owner. Confirm that only their device appears. A second account must not see it.
2. Start Wokwi. Within five seconds, `last_seen` and the three primary sensors should update. Confirm Realtime reports connected. With a signed-in client, verify `select device_secret` and `select *` on `devices` are denied. Verify Realtime does not expose that column after the column grants.
3. Turn off simulated Wi-Fi. After **20 seconds**, the app must show offline and disable commands. Restore Wi-Fi and confirm the ESP32 queue drains with original historical timestamps.
4. Request watering. The UI must first show pending, then acknowledge subsequent telemetry or a `pump_start` event. The visualization waters only while fresh `pump_on` telemetry is true. A three-second pulse may occur entirely between heartbeats; its event confirms it happened, but must not animate it afterward. Try again within 60 seconds; cooldown must block it.
5. Save manual mode. Wait for `devices.mode = 'manual'`. Toggle LED, fan, and heater separately. Confirm UI activation follows device telemetry. Stop and confirm the fan before enabling the heater, and vice versa.
6. Empty the reservoir and inject a soil fault; watering must be blocked. Inject an invalid temperature or a sensor fault; climate activation must be blocked. At 35°C or the configured lower cutoff, heater activation must be blocked. Observe the ten-minute manual climate timeout.
7. Change thresholds and confirm a `settings_applied` event. Save from two open clients to verify a stale settings form fails with a conflict rather than overwriting newer changes.
8. Let history accumulate. Verify the 1-hour, 24-hour, and 7-day views, original timestamps after an outage, humidity, and copied CSV. Seven days can exceed Supabase's 1,000-row response cap; pagination is implemented.
9. Test sign-up confirmation, sign-in, sign-out, and password reset on the deployed web origin and an Android device. iOS requires macOS/Xcode for build and callback verification.

## Builds and local QA

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web --release
flutter build apk --debug
```

The Android template uses debug signing. Configure your private release keystore before distributing a production APK/AAB; no signing key is included. The Android manifest includes Internet access for release builds. iOS source and callback registration are included, but cannot be compiled or signed on Windows.

Optional PostgreSQL and browser checks use Node only for QA, not in the shipped Flutter application:

```powershell
npm.cmd install --prefix .dart_tool/qa @electric-sql/pglite playwright pngjs
# SQL execution is currently withheld. Static syntax/contract review only:
python scripts/review_migration.py
python -m http.server 4173 --bind 127.0.0.1 --directory build/web
# In another terminal, with Chrome installed:
node scripts/browser_check.cjs
node scripts/verify_chrome_rendering.cjs
```

The optional PostgreSQL execution harness is gated while approval is pending. Its previous result applies to the earlier draft. The new revision has only been parsed/reviewed; no new database execution is claimed. The static parser requires `python -m pip install pglast`. Live and disposable database execution both remain subject to your approval.

Browser screenshots and error output are written to `build/qa`. Regenerate platform icons from the original SVG with `node scripts/render_brand.cjs` if the mark changes.

## Supplied documentation

The original SQL, Turkish API contract, Word report, and starter README content are preserved. The pasted request ends immediately after “Analytics and historical data / Include:”; the documented 1-hour / 24-hour / 7-day ranges and event history were implemented from `API_SOZLESMESI.md`.
