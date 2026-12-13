-- ============================================================================
-- Akıllı IoT Bitki Bakım Sistemi — Supabase PostgreSQL Şeması (Ödev 2 Uyumlu)
-- ============================================================================
-- Gereksinimler: R1-R9, F6-F8, H5 (ESP32'ye service_role anahtarı gömülmez!)
-- Bu dosyayı Supabase Dashboard > SQL Editor içine yapıştırıp çalıştırın.
-- ============================================================================

create extension if not exists pgcrypto;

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

-- Devices politikaları (Not: mobil uygulama device_secret sütununu okumamalıdır)
create policy "owner_select_devices" on public.devices
  for select to authenticated using (owner_id = auth.uid());
create policy "owner_update_devices" on public.devices
  for update to authenticated using (owner_id = auth.uid());
create policy "owner_insert_devices" on public.devices
  for insert to authenticated with check (owner_id = auth.uid());

-- Sensor readings politikaları
create policy "owner_select_readings" on public.sensor_readings
  for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = auth.uid()));

-- Device settings politikaları
create policy "owner_select_settings" on public.device_settings
  for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = auth.uid()));
create policy "owner_update_settings" on public.device_settings
  for update to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = auth.uid()));

-- Device events politikaları
create policy "owner_select_events" on public.device_events
  for select to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.owner_id = auth.uid()));

-- ============================================================================
-- ESP32 GÜVENLİ RPC FONKSİYONLARI (anon key + device_secret, service_role YOK!)
-- ============================================================================

-- A) Canlı durum gönder + güncel ayarları al (ESP32 her 5 saniyede çağırır -> R7)
create or replace function public.device_heartbeat_and_get_settings(
  p_device_id uuid,
  p_device_secret text,
  p_payload jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings jsonb;
begin
  if not exists (
    select 1 from public.devices
    where id = p_device_id and device_secret = p_device_secret
  ) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;

  update public.devices set
    last_seen            = now(),
    mode                 = coalesce(p_payload->>'mode', mode),
    current_moisture     = (p_payload->>'moisture')::real,
    current_temperature  = (p_payload->>'temperature')::real,
    current_air_humidity = (p_payload->>'air_humidity')::real,
    current_light_lux    = (p_payload->>'light_lux')::real,
    water_ok             = coalesce((p_payload->>'water_ok')::boolean, water_ok),
    pump_on              = coalesce((p_payload->>'pump_on')::boolean, false),
    led_on               = coalesce((p_payload->>'led_on')::boolean, false),
    fan_on               = coalesce((p_payload->>'fan_on')::boolean, false),
    heater_on            = coalesce((p_payload->>'heater_on')::boolean, false),
    sensor_fault         = coalesce((p_payload->>'sensor_fault')::boolean, false),
    sensor_fault_detail  = coalesce(p_payload->>'sensor_fault_detail', ''),
    daily_light_minutes  = coalesce((p_payload->>'daily_light_minutes')::integer, 0),
    offline_queue_count  = coalesce((p_payload->>'offline_queue_count')::integer, 0)
  where id = p_device_id;

  select to_jsonb(s) into v_settings
  from public.device_settings s
  where s.device_id = p_device_id;

  return coalesce(v_settings, '{}'::jsonb);
end;
$$;

-- B) Geçmiş ölçümleri tekli/toplu (kuyruk boşaltma) ekle — kopyasız (R6)
create or replace function public.device_ingest_readings(
  p_device_id uuid,
  p_device_secret text,
  p_readings jsonb
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if not exists (
    select 1 from public.devices
    where id = p_device_id and device_secret = p_device_secret
  ) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;

  insert into public.sensor_readings (
    device_id, recorded_at, moisture, temperature, air_humidity, light_lux, water_ok
  )
  select
    p_device_id,
    coalesce((r->>'recorded_at')::timestamptz, now()),
    (r->>'moisture')::real,
    (r->>'temperature')::real,
    (r->>'air_humidity')::real,
    (r->>'light_lux')::real,
    coalesce((r->>'water_ok')::boolean, true)
  from jsonb_array_elements(p_readings) as r
  on conflict (device_id, recorded_at) do nothing;

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- C) Olay / uyarı kayıtlarını ekle
create or replace function public.device_ingest_events(
  p_device_id uuid,
  p_device_secret text,
  p_events jsonb
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if not exists (
    select 1 from public.devices
    where id = p_device_id and device_secret = p_device_secret
  ) then
    raise exception 'unauthorized_device' using errcode = '42501';
  end if;

  insert into public.device_events (device_id, recorded_at, event_type, details)
  select
    p_device_id,
    coalesce((e->>'recorded_at')::timestamptz, now()),
    e->>'event_type',
    coalesce(e->'details', '{}'::jsonb)
  from jsonb_array_elements(p_events) as e;

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

grant execute on function public.device_heartbeat_and_get_settings(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.device_ingest_readings(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.device_ingest_events(uuid, text, jsonb) to anon, authenticated;

-- Realtime (Web/Mobil uygulama canlı abonelik için)
alter publication supabase_realtime add table public.devices;
alter publication supabase_realtime add table public.device_events;

-- ============================================================================
-- ÖRNEK İLK TEST CİHAZI (Kullanıcı oluşturduktan sonra owner_id'yi güncelleyin)
-- ============================================================================
-- insert into public.devices (id, name, plant_name, device_secret)
-- values ('00000000-0000-0000-0000-000000000001', 'Wokwi Saksı-1', 'Monstera', 'WOKWI_TEST_SECRET_2026');
--
-- insert into public.device_settings (device_id)
-- values ('00000000-0000-0000-0000-000000000001');
