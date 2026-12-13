-- Read-only, credential-free catalog and configuration audit. No secret values.
select jsonb_build_object(
  'server_version', current_setting('server_version'),
  'tables', (select jsonb_agg(jsonb_build_object('name', c.relname, 'rls', c.relrowsecurity,
    'replica_identity', c.relreplident)) from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname in ('devices','device_settings','sensor_readings','device_events')),
  'columns', (select jsonb_agg(jsonb_build_object('table',table_name,'name',column_name,
    'type',data_type,'nullable',is_nullable,'default',column_default) order by table_name,ordinal_position)
    from information_schema.columns where table_schema='public'
    and table_name in ('devices','device_settings','sensor_readings','device_events')),
  'constraints', (select jsonb_agg(jsonb_build_object('table',c.conrelid::regclass::text,
    'name',c.conname,'validated',c.convalidated,'definition',pg_get_constraintdef(c.oid)))
    from pg_constraint c where c.conrelid in ('public.devices'::regclass,'public.device_settings'::regclass,
      'public.sensor_readings'::regclass,'public.device_events'::regclass)),
  'triggers', (select jsonb_agg(jsonb_build_object('table',tgrelid::regclass::text,
    'name',tgname,'enabled',tgenabled,'definition',pg_get_triggerdef(oid))) from pg_trigger
    where not tgisinternal and tgrelid in ('public.devices'::regclass,'public.device_settings'::regclass,
      'public.sensor_readings'::regclass,'public.device_events'::regclass)),
  'functions', (select jsonb_agg(jsonb_build_object('name',p.proname,'arguments',pg_get_function_identity_arguments(p.oid),
    'result',pg_get_function_result(p.oid),'security_definer',p.prosecdef,'config',p.proconfig,
    'body_md5',md5(p.prosrc),'public_execute',exists(select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
      where a.grantee=0 and a.privilege_type='EXECUTE'),
    'anon_execute',has_function_privilege('anon',p.oid,'execute'),
    'authenticated_execute',has_function_privilege('authenticated',p.oid,'execute')))
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'
    and p.proname in ('device_heartbeat_and_get_settings','device_ingest_readings','device_ingest_events','plantcare_validate_settings')),
  'policies', (select jsonb_agg(to_jsonb(p)) from pg_policies p where schemaname='public'
    and tablename in ('devices','device_settings','sensor_readings','device_events')),
  'column_permissions', (select jsonb_agg(jsonb_build_object('role',r.name,'table',c.relname,'column',a.attname,
    'select',has_column_privilege(r.name,c.oid,a.attnum,'SELECT'),
    'update',has_column_privilege(r.name,c.oid,a.attnum,'UPDATE'),
    'insert',has_column_privilege(r.name,c.oid,a.attnum,'INSERT')))
    from pg_class c join pg_namespace n on n.oid=c.relnamespace join pg_attribute a on a.attrelid=c.oid
    cross join (values ('anon'),('authenticated')) r(name) where n.nspname='public'
    and c.relname in ('devices','device_settings','sensor_readings','device_events') and a.attnum>0 and not a.attisdropped),
  'publication', (select jsonb_agg(to_jsonb(p)) from pg_publication_tables p where pubname='supabase_realtime'),
  'registered_users', (select jsonb_agg(jsonb_build_object('id',id,'confirmed',email_confirmed_at is not null,
    'anonymous',is_anonymous,'banned',banned_until>now())) from auth.users),
  'devices', (select jsonb_agg(jsonb_build_object('id',id,'owner_id',owner_id,'name',name,'plant_name',plant_name,
    'last_seen',last_seen,'mode',mode,'outputs_off',not(pump_on or led_on or fan_on or heater_on),
    'secret_length',length(device_secret),'example_secret',device_secret='WOKWI_TEST_SECRET_2026')) from public.devices),
  'settings', (select jsonb_agg(to_jsonb(s)) from public.device_settings s),
  'row_counts', jsonb_build_object('devices',(select count(*) from public.devices),
    'settings',(select count(*) from public.device_settings),'readings',(select count(*) from public.sensor_readings),
    'events',(select count(*) from public.device_events))
) as plantcare_audit;
