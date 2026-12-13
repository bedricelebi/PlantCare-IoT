-- PLANTCARE LIVE DEPLOYMENT: PREPARED FOR REVIEW, NOT EXECUTED.
-- Apply only after the project owner explicitly approves this exact migration.
-- Self-contained: fresh Supabase OR existing supplied schema. Preserve all data/secrets.
-- Same tables/columns, defaults, and three ESP32 RPC signatures as the supplied contract.
-- Original supabase_schema.sql SHA-256: 9cc9d79c388c777c7641decde665d61c9d85226906464dcd4816a916bc861d5c
begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- ============================================================================
-- Akıllı IoT Bitki Bakım Sistemi — Supabase PostgreSQL Şeması (Ödev 2 Uyumlu)
-- ============================================================================
-- Gereksinimler: R1-R9, F6-F8, H5 (ESP32'ye service_role anahtarı gömülmez!)
-- Bu dosyayı Supabase Dashboard > SQL Editor içine yapıştırıp çalıştırın.
-- ============================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
set local search_path = public, extensions;

-- 1. CİHAZLAR + CANLI DURUM (R7: <= 15s canlı güncelleme için)
create table if not exists public.devices (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references auth.users(id) on delete cascade,
  name text not null default 'Saksı-1',
  plant_name text not null default 'Monstera',
  device_secret text not null default encode(gen_random_bytes(16), 'hex'),

  -- Canlı telemetri (ESP32 her 5s'de günceller -> R7 <= 15s sağlanır)
  last_seen timestamptz,
  mode text not null default 'auto' check (mode in ('auto', 'manual')),
  current_moisture real,
  current_temperature real,
  current_air_humidity real,
  current_light_lux real,
  water_ok boolean not null default true,

  -- Eyleyici durumları (K1 4-kanallı röle)
  pump_on boolean not null default false,
  led_on boolean not null default false,
  fan_on boolean not null default false,
  heater_on boolean not null default false,

  -- Sağlık ve kuyruk durumu
  sensor_fault boolean not null default false,
  sensor_fault_detail text not null default '',
  daily_light_minutes integer not null default 0,
  offline_queue_count integer not null default 0,

  created_at timestamptz not null default now()
);

-- 2. GEÇMİŞ SENSÖR ÖLÇÜMLERİ (R6: 10 dk periyotlu + kopyasız toplu aktarım)
create table if not exists public.sensor_readings (
  id bigserial primary key,
  device_id uuid not null references public.devices(id) on delete cascade,
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  moisture real,
  temperature real,
  air_humidity real,
  light_lux real,
  water_ok boolean not null default true,
  unique (device_id, recorded_at)
);

create index if not exists idx_sensor_readings_device_time
  on public.sensor_readings (device_id, recorded_at desc);

-- 3. OTOMASYON AYARLARI & MANUEL KOMUTLAR (R3, R4, R5, R7, R8)
create table if not exists public.device_settings (
  device_id uuid primary key references public.devices(id) on delete cascade,
  mode text not null default 'auto' check (mode in ('auto', 'manual')),

  -- Sulama (R3, R8)
  moisture_start real not null default 30.0 check (moisture_start between 5 and 90),
  moisture_stop real not null default 40.0 check (moisture_stop between 10 and 95),
  max_pump_sec real not null default 5.0 check (max_pump_sec > 0 and max_pump_sec <= 5.0),

  -- Aydınlatma (R4)
  light_threshold real not null default 1000.0 check (light_threshold >= 0),
  light_start_hour smallint not null default 7 check (light_start_hour between 0 and 23),
  light_end_hour smallint not null default 21 check (light_end_hour between 1 and 24),
  max_light_hours smallint not null default 14 check (max_light_hours between 1 and 14),

  -- İklimlendirme — Fan & PTC Isıtıcı (R5, R8)
  temp_cool_start real not null default 28.0,
  temp_cool_stop real not null default 25.0,
  temp_heat_start real not null default 18.0,
  temp_heat_stop real not null default 21.0,
  heater_cutoff_temp real not null default 35.0 check (heater_cutoff_temp <= 35.0),

  -- Kalibrasyon (Aşama 3)
  adc_dry integer not null default 3000,
  adc_wet integer not null default 1400,

  -- Manuel Kontrol (Mobil uygulama yazar, ESP32 <= 10s içinde uygular)
  -- Pompa için her tek seferlik 3s darbe isteğinde manual_pump_req_id 1 artırılır
  manual_pump_req_id bigint not null default 0,
  manual_led boolean not null default false,
  manual_fan boolean not null default false,
  manual_heater boolean not null default false,
  manual_climate_updated_at timestamptz,

  updated_at timestamptz not null default now(),
  constraint chk_moisture_hysteresis check (moisture_stop > moisture_start),
  constraint chk_cool_hysteresis check (temp_cool_start > temp_cool_stop),
  constraint chk_heat_hysteresis check (temp_heat_stop > temp_heat_start)
);

-- 4. OLAY VE UYARI KAYITLARI (Bildirimler ekranı için)
create table if not exists public.device_events (
  id bigserial primary key,
  device_id uuid not null references public.devices(id) on delete cascade,
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  event_type text not null,
  details jsonb not null default '{}'::jsonb
);

create index if not exists idx_device_events_device_time
  on public.device_events (device_id, recorded_at desc);

-- ============================================================================
-- ROW LEVEL SECURITY (RLS) — Kullanıcılar sadece kendi cihazlarını görür (H5)
-- ============================================================================
alter table public.devices enable row level security;
alter table public.sensor_readings enable row level security;
alter table public.device_settings enable row level security;
alter table public.device_events enable row level security;


-- Reset policies only on the four PlantCare tables; leave other tables untouched.
do $policies$
declare p record;
begin
  for p in select schemaname, tablename, policyname from pg_catalog.pg_policies
    where schemaname = 'public' and tablename in ('devices','device_settings','sensor_readings','device_events')
  loop
    execute format('drop policy %I on %I.%I', p.policyname, p.schemaname, p.tablename);
  end loop;
end;
$policies$;
create policy owner_select_devices on public.devices for select to authenticated
  using (owner_id = (select auth.uid()));
create policy owner_update_devices on public.devices for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy owner_select_readings on public.sensor_readings for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = (select auth.uid())));
create policy owner_select_settings on public.device_settings for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = (select auth.uid())));
create policy owner_update_settings on public.device_settings for update to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = (select auth.uid()))) with check (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = (select auth.uid())));
create policy owner_select_events on public.device_events for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = (select auth.uid())));
create index if not exists idx_devices_owner on public.devices(owner_id);
revoke create on schema public from public, anon, authenticated;
grant usage on schema public to anon, authenticated;
-- Revoke old COLUMN grants too; table-level REVOKE does not remove them.
do $columns$
declare t text; cols text;
begin
  foreach t in array array['devices','device_settings','sensor_readings','device_events'] loop
    select string_agg(quote_ident(attname), ', ' order by attnum) into cols
      from pg_catalog.pg_attribute where attrelid = ('public.' || t)::regclass
      and attnum > 0 and not attisdropped;
    execute format('revoke select (%s), insert (%s), update (%s), references (%s) on public.%I from public, anon, authenticated', cols, cols, cols, cols, t);
  end loop;
end;
$columns$;
revoke all on sequence public.sensor_readings_id_seq, public.device_events_id_seq from public, anon, authenticated;
-- SECURITY HARDENING
-- RLS limits rows, not columns. Remove broad grants before allowing safe fields.
revoke all on public.devices from public, anon, authenticated;
grant select (id, owner_id, name, plant_name, last_seen, mode,
  current_moisture, current_temperature, current_air_humidity, current_light_lux,
  water_ok, pump_on, led_on, fan_on, heater_on, sensor_fault, sensor_fault_detail,
  daily_light_minutes, offline_queue_count, created_at)
  on public.devices to authenticated;
grant update (name, plant_name) on public.devices to authenticated;
-- Provisioning, ownership assignment, and secret rotation belong to an administrator.
drop policy if exists owner_insert_devices on public.devices;

revoke all on public.sensor_readings, public.device_events, public.device_settings
  from public, anon, authenticated;
grant select on public.sensor_readings, public.device_events, public.device_settings to authenticated;
grant update (mode, moisture_start, moisture_stop, max_pump_sec, light_threshold,
  light_start_hour, light_end_hour, max_light_hours, temp_cool_start,
  temp_cool_stop, temp_heat_start, temp_heat_stop, heater_cutoff_temp, adc_dry,
  adc_wet, manual_pump_req_id, manual_led, manual_fan, manual_heater,
  manual_climate_updated_at, updated_at) on public.device_settings to authenticated;

-- Protect direct REST writes as well as application validation.
create or replace function public.plantcare_validate_settings()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_device public.devices%rowtype;
begin
  if new.manual_fan and new.manual_heater then
    raise exception 'Fan and heater are mutually exclusive' using errcode = '23514';
  end if;
  if not (new.temp_heat_start >= -10 and new.temp_heat_start < new.temp_heat_stop
    and new.temp_heat_stop < new.temp_cool_stop
    and new.temp_cool_stop < new.temp_cool_start
    and new.temp_cool_start < new.heater_cutoff_temp
    and new.heater_cutoff_temp <= 35) then
    raise exception 'Invalid or unsafe climate thresholds' using errcode = '23514';
  end if;
  if not (new.light_start_hour < new.light_end_hour
    and new.max_light_hours <= new.light_end_hour - new.light_start_hour
    and new.light_threshold >= 0 and new.light_threshold <= 1000000
    and new.adc_wet >= 200 and new.adc_wet < new.adc_dry and new.adc_dry <= 3900
    and new.moisture_start between 5 and 90
    and new.moisture_stop between 10 and 95 and new.moisture_stop > new.moisture_start
    and new.max_pump_sec > 0 and new.max_pump_sec <= 5) then
    raise exception 'Invalid watering, lighting or ADC settings' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    -- Accept older clients' OFF payloads without renewing another climate output.
    -- A pure OFF update never extends the existing active-output window.
    if new.manual_pump_req_id = old.manual_pump_req_id
      and ((old.manual_led and not new.manual_led)
        or (old.manual_fan and not new.manual_fan)
        or (old.manual_heater and not new.manual_heater))
      and not ((new.manual_led and not old.manual_led)
        or (new.manual_fan and not old.manual_fan)
        or (new.manual_heater and not old.manual_heater)) then
      new.manual_climate_updated_at := old.manual_climate_updated_at;
    end if;
    if new.device_id <> old.device_id then
      raise exception 'Device association is immutable' using errcode = '23514';
    end if;
    if new.manual_pump_req_id <> old.manual_pump_req_id
      and new.manual_pump_req_id <> old.manual_pump_req_id + 1 then
      raise exception 'Watering request must increment by exactly one' using errcode = '23514';
    end if;
    -- Lock telemetry while validating a newly requested activation.
    if new.manual_pump_req_id <> old.manual_pump_req_id
      or (new.manual_led and not old.manual_led)
      or (new.manual_fan and not old.manual_fan)
      or (new.manual_heater and not old.manual_heater)
      or ((new.manual_climate_updated_at is distinct from old.manual_climate_updated_at
           or new.mode is distinct from old.mode)
          and (new.manual_led or new.manual_fan or new.manual_heater)) then
      select * into v_device from public.devices where id = new.device_id for update;
      if v_device.last_seen is null or clock_timestamp() - v_device.last_seen >= interval '20 seconds' then
        raise exception 'Device offline' using errcode = '23514';
      end if;
      if v_device.sensor_fault then
        raise exception 'Resolve sensor fault before activation' using errcode = '23514';
      end if;
      if new.manual_pump_req_id <> old.manual_pump_req_id then
        if not v_device.water_ok or v_device.current_moisture is null or v_device.pump_on then
          raise exception 'Watering unavailable' using errcode = '23514';
        end if;
        if exists (select 1 from public.device_events where device_id = new.device_id
          and event_type in ('pump_start', 'pump_stop')
          and recorded_at > clock_timestamp() - interval '60 seconds') then
          raise exception 'Watering cooldown active' using errcode = '23514';
        end if;
      end if;
      if new.manual_led or new.manual_fan or new.manual_heater then
        if new.mode <> 'manual' or v_device.mode <> 'manual' then
          raise exception 'Wait for confirmed manual mode' using errcode = '23514';
        end if;
      end if;
      if new.manual_fan or new.manual_heater then
        if v_device.current_temperature is null or v_device.current_temperature < -10
          or v_device.current_temperature > 60 then
          raise exception 'Valid temperature required' using errcode = '23514';
        end if;
        if (new.manual_fan and v_device.heater_on) or (new.manual_heater and v_device.fan_on) then
          raise exception 'Wait for opposite actuator to stop' using errcode = '23514';
        end if;
      end if;
      if new.manual_heater and v_device.current_temperature >= least(35, new.heater_cutoff_temp) then
        raise exception 'Heater safety cutoff reached' using errcode = '23514';
      end if;
      if new.manual_led and v_device.daily_light_minutes >= new.max_light_hours * 60 then
        raise exception 'Daily lighting limit reached' using errcode = '23514';
      end if;
    end if;
    if new.manual_fan is distinct from old.manual_fan
      or new.manual_heater is distinct from old.manual_heater
      or new.manual_climate_updated_at is distinct from old.manual_climate_updated_at then
      new.manual_climate_updated_at := clock_timestamp();
    end if;
    new.updated_at := greatest(clock_timestamp(), old.updated_at + interval '1 microsecond');
  else
    if new.manual_pump_req_id <> 0 or new.manual_led or new.manual_fan or new.manual_heater then
      raise exception 'Provision new devices with all manual outputs off' using errcode = '23514';
    end if;
    new.manual_climate_updated_at := null;
    new.updated_at := clock_timestamp();
  end if;
  return new;
end;
$$;
-- Trigger needs telemetry access; ordinary users only have SELECT on safe columns.
alter function public.plantcare_validate_settings() security definer;
revoke all on function public.plantcare_validate_settings() from public, anon, authenticated;
drop trigger if exists plantcare_settings_guard on public.device_settings;
create trigger plantcare_settings_guard before insert or update on public.device_settings
  for each row execute function public.plantcare_validate_settings();

-- Pin the search path and fully qualify objects in SECURITY DEFINER routines.
create or replace function public.device_heartbeat_and_get_settings(
  p_device_id uuid, p_device_secret text, p_payload jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_settings jsonb;
begin
  if not exists (select 1 from public.devices where id = p_device_id and device_secret = p_device_secret) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;
  if jsonb_typeof(p_payload) <> 'object' or octet_length(p_payload::text) > 16384 or p_payload is null then
    raise exception 'Invalid heartbeat payload' using errcode = '22023';
  end if;
  if (p_payload ? 'mode') and (p_payload->>'mode') not in ('auto', 'manual') then
    raise exception 'Invalid mode' using errcode = '22023';
  end if;
  update public.devices set
    last_seen = clock_timestamp(), mode = coalesce(p_payload->>'mode', mode),
    -- Missing readings deliberately become NULL so the UI never presents an old
    -- sensor value with a new heartbeat as a fresh measurement.
    current_moisture = case when (p_payload->>'moisture')::real between 0 and 100 then (p_payload->>'moisture')::real end,
    current_temperature = case when (p_payload->>'temperature')::real between -100 and 150 then (p_payload->>'temperature')::real end,
    current_air_humidity = case when (p_payload->>'air_humidity')::real between 0 and 100 then (p_payload->>'air_humidity')::real end,
    current_light_lux = case when (p_payload->>'light_lux')::real between 0 and 1000000 then (p_payload->>'light_lux')::real end,
    water_ok = coalesce((p_payload->>'water_ok')::boolean, water_ok),
    pump_on = coalesce((p_payload->>'pump_on')::boolean, false),
    led_on = coalesce((p_payload->>'led_on')::boolean, false),
    fan_on = coalesce((p_payload->>'fan_on')::boolean, false),
    heater_on = coalesce((p_payload->>'heater_on')::boolean, false),
    sensor_fault = coalesce((p_payload->>'sensor_fault')::boolean, false),
    sensor_fault_detail = left(coalesce(p_payload->>'sensor_fault_detail', ''), 1024),
    daily_light_minutes = greatest(0, coalesce((p_payload->>'daily_light_minutes')::integer, 0)),
    offline_queue_count = greatest(0, coalesce((p_payload->>'offline_queue_count')::integer, 0))
    where id = p_device_id;
  select to_jsonb(s) into v_settings from public.device_settings s where s.device_id = p_device_id;
  return coalesce(v_settings, '{}'::jsonb);
end;
$$;

create or replace function public.device_ingest_readings(
  p_device_id uuid, p_device_secret text, p_readings jsonb
) returns integer language plpgsql security definer set search_path = '' as $$
declare v_count integer;
begin
  if not exists (select 1 from public.devices where id = p_device_id and device_secret = p_device_secret) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;
  if p_readings is null or jsonb_typeof(p_readings) <> 'array' then
    raise exception 'Expected readings array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_readings) > 1000 or octet_length(p_readings::text) > 1048576 then
    raise exception 'Readings batch too large' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_readings) r where jsonb_typeof(r) <> 'object') then
    raise exception 'Every reading must be an object' using errcode = '22023';
  end if;
  insert into public.sensor_readings(device_id, recorded_at, moisture, temperature, air_humidity, light_lux, water_ok)
    select p_device_id, coalesce((r->>'recorded_at')::timestamptz, clock_timestamp()),
      case when (r->>'moisture')::real between 0 and 100 then (r->>'moisture')::real end,
      case when (r->>'temperature')::real between -100 and 150 then (r->>'temperature')::real end,
      case when (r->>'air_humidity')::real between 0 and 100 then (r->>'air_humidity')::real end,
      case when (r->>'light_lux')::real between 0 and 1000000 then (r->>'light_lux')::real end,
      coalesce((r->>'water_ok')::boolean, true)
    from jsonb_array_elements(p_readings) as r
    on conflict (device_id, recorded_at) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.device_ingest_events(
  p_device_id uuid, p_device_secret text, p_events jsonb
) returns integer language plpgsql security definer set search_path = '' as $$
declare v_count integer;
begin
  if not exists (select 1 from public.devices where id = p_device_id and device_secret = p_device_secret) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;
  if p_events is null or jsonb_typeof(p_events) <> 'array' then
    raise exception 'Expected events array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_events) > 1000 or octet_length(p_events::text) > 1048576 then
    raise exception 'Events batch too large' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_events) e where jsonb_typeof(e) <> 'object'
      or nullif(btrim(e->>'event_type'), '') is null or length(e->>'event_type') > 120) then
    raise exception 'Every event requires a nonempty event_type of at most 120 characters' using errcode = '22023';
  end if;
  -- Do not invent event IDs or dedup keys: firmware event ingestion is not idempotent.
  insert into public.device_events(device_id, recorded_at, event_type, details)
    select p_device_id, coalesce((e->>'recorded_at')::timestamptz, clock_timestamp()),
      left(e->>'event_type', 120), coalesce(e->'details', '{}'::jsonb)
    from jsonb_array_elements(p_events) as e;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- All functions now exist, including on a fresh project. Revoke defaults before
-- granting the three firmware entry points; nothing is exposed until COMMIT.
revoke all on function public.device_heartbeat_and_get_settings(uuid, text, jsonb) from public, anon, authenticated;
revoke all on function public.device_ingest_readings(uuid, text, jsonb) from public, anon, authenticated;
revoke all on function public.device_ingest_events(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.device_heartbeat_and_get_settings(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.device_ingest_readings(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.device_ingest_events(uuid, text, jsonb) to anon, authenticated;

-- Enforce finite numeric input at the database boundary. NOT VALID permits an
-- existing project to migrate without silently rewriting historic telemetry.
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.devices'::regclass and conname = 'plantcare_finite_live') then
    alter table public.devices add constraint plantcare_finite_live check (
      (current_moisture is null or current_moisture between 0 and 100) and
      (current_temperature is null or current_temperature between -100 and 150) and
      (current_air_humidity is null or current_air_humidity between 0 and 100) and
      (current_light_lux is null or current_light_lux between 0 and 1000000)
    ) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.sensor_readings'::regclass and conname = 'plantcare_finite_history') then
    alter table public.sensor_readings add constraint plantcare_finite_history check (
      (moisture is null or moisture between 0 and 100) and
      (temperature is null or temperature between -100 and 150) and
      (air_humidity is null or air_humidity between 0 and 100) and
      (light_lux is null or light_lux between 0 and 1000000)
    ) not valid;
  end if;
end $$;


-- Realtime: refresh membership for only these tables, preserving unrelated members.
-- Keep old records to primary keys; do not replicate full old device secrets.
alter table public.devices replica identity default;
alter table public.device_events replica identity default;
do $publication$
declare t text;
begin
  if not exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  if exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime' and puballtables) then
    raise exception 'Use an explicit-table supabase_realtime publication before deploying PlantCare';
  end if;
  foreach t in array array['devices','device_events'] loop
    if exists (select 1 from pg_catalog.pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime drop table public.%I', t);
    end if;
    execute format('alter publication supabase_realtime add table public.%I', t);
  end loop;
end;
$publication$;
notify pgrst, 'reload schema';
commit;
