# Backend security review

The original `supabase_schema.sql` is preserved. The current prepared migration is self-contained and includes its tables plus security setup in one transaction. **Do not apply either file until the project owner approves the migration.** The revised SQL has been parsed offline but not executed; prior local PostgreSQL results refer to the earlier draft. See [Live deployment packet](LIVE_DEPLOYMENT.md) for the exact approval boundary.

| Finding in supplied SQL | Resolution in migration/application |
|---|---|
| Owner RLS restricts rows but broad grants permit selecting `device_secret` | Revoke table grants, allow authenticated SELECT only on named safe device columns; the application always projects those columns |
| Owner UPDATE can forge sensor/output state or change ownership/secret | Allow UPDATE only on `name` and `plant_name`; telemetry writes remain firmware RPC-only |
| Owner INSERT permits arbitrary initial device fields while no settings INSERT policy exists | Revoke client provisioning; administrator initializes the device and settings atomically |
| Functions inherit PostgreSQL's PUBLIC EXECUTE default | Explicitly revoke PUBLIC/anon/authenticated, then grant only the three secret-authenticated hardware RPCs to anon and authenticated |
| SECURITY DEFINER uses a mutable public search path | Replace compatible RPC bodies with an empty search path and fully qualified table references |
| Direct REST updates bypass frontend validation | Settings trigger enforces calibration, thresholds, interlocks, exact pump increments, fresh telemetry for activation, reservoir/fault checks, and heater cutoff |
| Client-controlled manual climate timestamps can defer expiry | Server timestamps manual climate changes; `updated_at` is server-owned and monotonic for conflict detection |
| Concurrent read/increment/write can lose a watering request | REST writes compare previous `updated_at` and `manual_pump_req_id`; a zero-row update is a conflict |
| Oversized RPC input has no application-level bound | Heartbeats limited to 16 KiB; history/events limited to 1,000 rows and 1 MiB per batch (larger than the firmware's documented 480-record buffer) |
| NaN, infinity, or negative sensor sentinels can break display or lose fault reporting | Normalize invalid numeric readings to NULL during ingestion and retain fault fields; additional finite-value constraints guard future direct writes |
| Old column grants can survive a table-level revoke | Revoke prior SELECT/INSERT/UPDATE/REFERENCES column grants on all four contract tables before applying the allowlist |
| Renewing a timestamp with stale requested outputs may bypass new-activation checks | Validate timestamp/mode renewal with active requested outputs as an activation |
| Broad Realtime messages can unnecessarily contain device values | Request identifiers only; re-fetch explicit safe columns, omit DELETE subscriptions, retain primary-key replica identity |
| Switching authenticated identities could leave another account's workspace cached | Clear all device/history/command state before loading the new identity; stale async work is discarded |
| Native persisted Auth tokens used preferences storage | Prepare project-scoped secure native session/PKCE storage; browser continues SDK storage over HTTPS |

The trigger can only supplement the firmware. Cloud heartbeats can be several seconds old and a network write can commit before its response is lost. The ESP32 retains final thermal, hydraulic, pulse, cooldown, and electrical safety authority.

## Firmware compatibility

All original tables, field names, and these signatures remain intact:

```text
device_heartbeat_and_get_settings(p_device_id uuid, p_device_secret text, p_payload jsonb) → jsonb
device_ingest_readings(p_device_id uuid, p_device_secret text, p_readings jsonb) → integer
device_ingest_events(p_device_id uuid, p_device_secret text, p_events jsonb) → integer
```

`anon` must retain EXECUTE on these functions for the existing firmware. Every function checks the device ID/secret before accessing data. Secret values remain in the supplied column, but owner clients cannot select them. No unsupported firmware claim or change to its payload is required. The firmware's legacy Bearer header should continue using the public legacy anon JWT, even if the application uses a newer publishable key.

## Remaining deployment work

- Verify column grants over a real authenticated PostgREST request and Realtime channel. Never weaken grants to make an accidental `select *` work.
- Keep live device secrets out of public Wokwi source. The previously documented example secret is a test value, not a production credential. Rotate any exposed secret as an administrator.
- Configure Supabase Auth redirect allowlists, email delivery, and password policy for deployment. Serve web builds over HTTPS. Client public keys are not confidential and cannot replace RLS.
- API rate limits, database backups, and monitoring belong to deployment configuration. Knowing a per-device secret grants hardware ingestion access until it is rotated.
- `device_ingest_events` has no uniqueness key in the original contract. Event retries can duplicate rows; unlike sensor readings, event ingestion is not claimed to be idempotent. Adding reliable deduplication requires agreement on a firmware event identifier.
- Existing invalid rows are not rewritten. Finite-reading constraints use `NOT VALID` and enforce future writes; administrators may inspect old rows before validating constraints against historical data.

Primary references: [Supabase column privileges](https://supabase.com/docs/guides/database/postgres/column-level-security), [database function security](https://supabase.com/docs/guides/database/functions), [Realtime Postgres Changes](https://supabase.com/docs/guides/realtime/postgres-changes).
