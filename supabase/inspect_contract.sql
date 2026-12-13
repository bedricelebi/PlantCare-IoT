-- READ-ONLY inspection for review/after approved deployment. No data/DDL changes.
select current_database() as database_name, current_user as database_role;
select tablename, rowsecurity from pg_catalog.pg_tables
where schemaname = 'public' and tablename in ('devices','device_settings','sensor_readings','device_events');
select table_name, column_name, data_type, is_nullable from information_schema.columns
where table_schema = 'public' and table_name in ('devices','device_settings','sensor_readings','device_events')
order by table_name, ordinal_position;
select tablename, policyname, roles, cmd, qual, with_check from pg_catalog.pg_policies
where schemaname = 'public' and tablename in ('devices','device_settings','sensor_readings','device_events');
select table_name, column_name, privilege_type, grantee from information_schema.column_privileges
where table_schema = 'public' and table_name in ('devices','device_settings','sensor_readings','device_events')
  and grantee in ('anon','authenticated','PUBLIC') order by table_name, grantee, column_name;
select p.proname, p.prosecdef, p.proconfig, pg_catalog.pg_get_function_identity_arguments(p.oid) as arguments
from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in
('device_heartbeat_and_get_settings','device_ingest_readings','device_ingest_events','plantcare_validate_settings');
select pubname, schemaname, tablename from pg_catalog.pg_publication_tables
where pubname = 'supabase_realtime';
-- After provisioning, these checks reveal counts only, never secrets.
select has_column_privilege('authenticated', 'public.devices', 'device_secret', 'select') as secret_read_must_be_false,
  has_column_privilege('authenticated', 'public.devices', 'pump_on', 'update') as telemetry_write_must_be_false,
  has_table_privilege('anon', 'public.devices', 'select') as anon_read_must_be_false;
select count(*) filter (where owner_id is null) as unassigned_devices,
  count(*) filter (where length(device_secret) < 16 or device_secret = 'WOKWI_TEST_SECRET_2026') as weak_or_example_secrets
from public.devices;
