# Akıllı IoT Bitki Bakım Sistemi — Web / Mobil Uygulama & Simülasyon Arayüz Sözleşmesi

Bu belge, **Wokwi ESP32 simülasyonu** ile **Web/Mobil uygulama** geliştiricisinin ortak çalışacağı kesin veri sözleşmesini tanımlar. Ödev 1 (Proje Planı) ve Ödev 2 (Proje Analizi ve Kavram Seçimi) dokümanlarındaki tüm gereksinimlerle (`R1`–`R10`, `F1`–`F8`, `H1`–`H5`) birebir uyumludur.

---

## 1. İki Doküman Arasındaki Farklar ve Çözülen Çelişkiler

1. **4 Eyleyici (PDF 2'ye Göre):**
   - PDF 1'de sadece Pompa + Grow LED vardı. PDF 2'de **Soğutma Fanı** ve **20W PTC Isıtıcı** eklendi.
   - Uygulama ana panelinde **4 eyleyici rozeti** (`Pompa`, `Grow LED`, `Fan`, `Isıtıcı`) ve **su haznesi + sensör arıza** rozetleri gösterilmelidir.
2. **R7 (`≤ 10s / ≤ 15s`) ↔ Bölüm 8 (`10 dk / 30 s`) Çelişkisinin Çözümü:**
   - Geçmiş veriler (`sensor_readings`) yine **10 dk** periyotla kaydedilir (R6'daki 72 saat = 432 kayıt hesabıyla birebir uyumlu).
   - Canlı takip için ESP32 her **5 saniyede** bir `device_heartbeat_and_get_settings` RPC'sini çağırır:
     - `devices` tablosundaki anlık sensör/röle durumlarını günceller → **R7 canlı güncelleme ≤ 5 s** (hedef ≤ 15 s).
     - Aynı yanıtta güncel `device_settings` satırını alır → **R7 eşik/manuel komut uygulaması ≤ 5 s** (hedef ≤ 10 s).
3. **Güvenlik (H5):**
   - ESP32 kodunda Supabase `service_role` anahtarı **kesinlikle bulunmaz**. ESP32 yalnızca `anon` key + cihaz kimliğine bağlı `device_secret` ile tanımlı RPC fonksiyonlarına yazar.

---

## 2. Mobil / Web Uygulama Ekranlarının Kullanacağı Tablolar

### A) Ana Panel (Canlı İzleme)
- **Kaynak:** `devices` tablosu (Supabase Realtime aboneliği + başlangıç `SELECT`)
- **Gösterilecek 3 ana kart (Ergonomi / R10):**
  - Toprak Nemi (`current_moisture`, `%`)
  - Hava Sıcaklığı (`current_temperature`, `°C`) *(isteğe bağlı alt satır: `current_air_humidity` `%`)*
  - Işık Şiddeti (`current_light_lux`, `lux`)
- **Durum Rozetleri:**
  - Çevrimiçi/Çevrimdışı: `now() - last_seen < 20s`
  - Eyleyiciler: `pump_on`, `led_on`, `fan_on`, `heater_on`
  - Güvenlik Uyarıları: `water_ok == false` ("Su Haznesi Boş!"), `sensor_fault == true` (`sensor_fault_detail`)
  - Günlük aydınlatma süresi: `daily_light_minutes` (maks 840 dk = 14 saat)

### B) Grafikler (Son 1 saat / 24 saat / 7 gün)
- **Kaynak:** `sensor_readings` tablosu (`ORDER BY recorded_at ASC`)
- **Sütunlar:** `recorded_at`, `moisture`, `temperature`, `air_humidity`, `light_lux`, `water_ok`
- **Not:** Çevrimdışı kesintiden (R6) sonra gelen kayıtlar orijinal `recorded_at` zaman damgasıyla eklenir ve `(device_id, recorded_at)` tekilliği sayesinde kopya oluşmaz.

### C) Otomasyon Ayarları (Eşikler & Mod)
- **Kaynak:** `device_settings` tablosu (`SELECT` + `UPDATE`)
- **Varsayılan Ödev 2 Değerleri:**

| Alan | Varsayılan | Açıklama |
|---|---:|---|
| `mode` | `'auto'` | `'auto'` veya `'manual'` |
| `moisture_start` / `moisture_stop` | `30` / `40` | Sulama histerezis eşikleri (%) |
| `max_pump_sec` | `5.0` | Tek darbede maks pompa süresi (≤ 5 s, R8) |
| `light_threshold` | `1000` | Grow LED alt ışık eşiği (lux, R4) |
| `light_start_hour` / `light_end_hour` | `7` / `21` | Aktif aydınlatma penceresi (07:00–21:00) |
| `max_light_hours` | `14` | Günlük maks aydınlatma süresi (saat) |
| `temp_cool_start` / `temp_cool_stop` | `28` / `25` | Fan açma/kapama eşikleri (°C, R5) |
| `temp_heat_start` / `temp_heat_stop` | `18` / `21` | Isıtıcı açma/kapama eşikleri (°C, R5) |
| `heater_cutoff_temp` | `35` | Isıtıcı acil kesme üst sınırı (≤ 35°C, R8) |
| `adc_dry` / `adc_wet` | `3000` / `1400` | Toprak nem sensörü ham ADC kalibrasyonu |

### D) Manuel Kontrol Ekranı (Güvenlik Korumalı)
- **Manuel Sulama Butonu:** `device_settings.manual_pump_req_id` değerini `+1` artırarak `UPDATE` eder.
  - ESP32 tek seferlik **3 s** sulama darbesi yapar ve **60 s** bekleme kilidi uygular.
  - Su haznesi boşsa veya toprak nem sensörü arızalıysa ESP32 komutu reddedip `pump_blocked_empty` / `sensor_fault` olayı yazar.
- **Manuel LED / Fan / Isıtıcı:** `mode = 'manual'` iken `manual_led`, `manual_fan`, `manual_heater` ve `manual_climate_updated_at = now()` güncellenir.
  - Fan ve ısıtıcı aynı anda `true` yapılmamalıdır (ESP32 donanım/yazılım kilidi zaten birbirini dışlar).
  - Manuel fan/ısıtıcı **10 dakika** sonra ESP32 tarafından otomatik olarak güvenli moda döndürülür.
  - Ortam sıcaklığı `≥ 35°C` ise ısıtıcı manuel modda dahi açılmaz (R8).

### E) Bildirimler / Olay Geçmişi
- **Kaynak:** `device_events` tablosu (Realtime + `ORDER BY recorded_at DESC`)
- **Olay Tipleri (`event_type`):**
  - `pump_start`, `pump_stop`, `pump_timeout`, `pump_blocked_empty`, `pump_cooldown_blocked`
  - `led_on`, `led_off`, `led_daily_limit`
  - `fan_on`, `fan_off`, `heater_on`, `heater_off`, `heater_cutoff`
  - `sensor_fault`, `sensor_recovered`
  - `wifi_reconnected`, `settings_applied`, `manual_timeout_auto_revert`

---

## 3. Wokwi ESP32 Pin ve Sensör Eşleşmesi (Değiştirilmedi)

| Bileşen (Ödev 2) | Pin / Adres | Wokwi Karşılığı |
|---|---|---|
| A1 — ESP32 DevKit | — | `board-esp32-devkit-c-v4` |
| U5 — Kapasitif Toprak Nem | ADC1 `GPIO34` | `wokwi-slide-potentiometer` (0–4095 ADC) |
| U3 — BME280 Sıcaklık/Nem | I²C `0x76` (`SDA=21`, `SCL=22`) | Custom Chip `chip-bme280` |
| U4 — BH1750 Işık Sensörü | I²C `0x23` (`SDA=21`, `SCL=22`) | Custom Chip `chip-bh1750` |
| S1 — Şamandıra Su Seviyesi | `GPIO27` (`INPUT_PULLUP`) | `wokwi-slide-switch` (LOW=Dolu, HIGH=Boş) |
| K1 IN1 — Pompa (M1) | `GPIO25` (Aktif-LOW) | `wokwi-relay-module (pnp)` + Mavi LED |
| K1 IN2 — Grow LED (LED1) | `GPIO26` (Aktif-LOW) | `wokwi-relay-module (pnp)` + Mor LED |
| K1 IN3 — Soğutma Fanı (M2) | `GPIO33` (Aktif-LOW) | `wokwi-relay-module (pnp)` + Turkuaz LED |
| K1 IN4 — PTC Isıtıcı (H1) | `GPIO32` (Aktif-LOW) | `wokwi-relay-module (pnp)` + Kırmızı LED |
| *(Test)* Wi-Fi Kesinti Anahtarı | `GPIO14` (`INPUT_PULLUP`) | `wokwi-slide-switch` (R6 kuyruk testi) |
