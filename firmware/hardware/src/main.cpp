/*
* ============================================================================
* Akilli IoT Bitki Bakim Sistemi — ESP32 Firmware (Wokwi + Gercek Donanim)
* Takim 24 — Odev 1 & Odev 2 (R1-R9, F1-F6) Birebir Uyumlu
* ============================================================================
* Pin Haritasi (Odev 2, Sayfa 9):
*   U5 Toprak Nem (ADC1)   : GPIO34
*   U3 BME280 (I2C 0x76)   : SDA=GPIO21, SCL=GPIO22
*   U4 BH1750 (I2C 0x23)   : SDA=GPIO21, SCL=GPIO22
*   S1 Samandira Su Seviye : GPIO27 (INPUT_PULLUP; LOW=Dolu, HIGH=Bos)
*   K1 IN1 Pompa (M1)      : GPIO25 (Aktif-LOW)
*   K1 IN2 Grow LED (LED1) : GPIO26 (Aktif-LOW)
*   K1 IN3 Sogutma Fani M2 : GPIO33 (Aktif-LOW)
*   K1 IN4 PTC Isitici H1  : GPIO32 (Aktif-LOW)
*   Test Wi-Fi Kesinti     : GPIO14 (INPUT_PULLUP; LOW=Online, HIGH=Offline)
*   Test Kapali Cevrim     : GPIO13 (INPUT_PULLUP; LOW=Fizik ACIK, HIGH=KAPALI)
* ============================================================================
*/

#include <Arduino.h>
#include <Wire.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <Adafruit_Sensor.h>
#include <Adafruit_BME280.h>
#include <BH1750.h>
#include <ArduinoJson.h>
#include <LiquidCrystal_I2C.h>
#include <time.h>
void enqueueEvent(const char*, const char*);
void runAutomation();


// ============================================================================
// 1. WI-FI VE SUPABASE AYARLARI (Supabase hazir olunca SUPABASE_ENABLED true)
// ============================================================================
const char* WIFI_SSID      = "Wokwi-GUEST";
const char* WIFI_PASSWORD  = "";

#include "plantcare_config.private.h"

// ============================================================================
// 2. DONANIM PINLERI (Odev 2 ile birebir ayni)
// ============================================================================
constexpr int PIN_SOIL_ADC     = 34;
constexpr int PIN_I2C_SDA      = 21;
constexpr int PIN_I2C_SCL      = 22;
constexpr int PIN_WATER_SWITCH = 27;
constexpr int PIN_WIFI_TEST    = 14;
constexpr int PIN_PHYS_SWITCH  = 13;

constexpr int PIN_RELAY_PUMP   = 25;
constexpr int PIN_RELAY_LED    = 26;
constexpr int PIN_RELAY_FAN    = 33;
constexpr int PIN_RELAY_HEATER = 32;

constexpr uint8_t RELAY_ON     = LOW;   // K1 aktif-LOW optokuplorlu role
constexpr uint8_t RELAY_OFF    = HIGH;

// ============================================================================
// 3. SISTEM SABITLERI & GUVENLIK LIMITLERI (R1-R8)
// ============================================================================
constexpr unsigned long SENSOR_PERIOD_MS       = 2000;   // F2/F3: 2 s periyot
constexpr unsigned long HEARTBEAT_PERIOD_MS    = 5000;   // R7: <=10s ayar, <=15s canli
constexpr unsigned long LOG_PERIOD_NORMAL_MS   = 600000; // R6: 10 dk (432 kayit = 72 saat)
constexpr unsigned long LOG_PERIOD_FAST_MS     = 10000;  // Demo hiz modu: 10 s
constexpr unsigned long PUMP_SOAK_WAIT_MS      = 15000;  // Sulama sonrasi dagilim beklemesi
constexpr unsigned long MANUAL_PUMP_MS         = 3000;   // Ergonomi: tek seferlik 3 s darbe
constexpr unsigned long MANUAL_PUMP_COOLDOWN   = 60000;  // Ergonomi: 60 s bekleme kilidi
constexpr unsigned long MANUAL_CLIMATE_TIMEOUT = 600000; // Ergonomi: 10 dk oto donus

constexpr float HARD_MAX_PUMP_SEC              = 5.0f;   // R8: <= 5.0 s (~82.5 mL)
constexpr float HARD_HEATER_CUTOFF_C           = 35.0f;  // R8: >= 35 C isitici kilit

constexpr int READING_QUEUE_CAP                = 432;    // R6: 72 saat x 6/saat
constexpr int EVENT_QUEUE_CAP                  = 48;     // R6: 48 olay (toplam 480 kayit)

// ============================================================================
// 4. VERI YAPILARI
// ============================================================================
struct Settings {
bool manualMode         = false;
float moistureStart     = 30.0f;
float moistureStop      = 40.0f;
float maxPumpSec        = 5.0f;
float lightThreshold    = 1000.0f;
int lightStartHour      = 7;
int lightEndHour        = 21;
int maxLightHours       = 14;
float tempCoolStart     = 28.0f;
float tempCoolStop      = 25.0f;
float tempHeatStart     = 18.0f;
float tempHeatStop      = 21.0f;
float heaterCutoffTemp  = 35.0f;
int adcDry              = 3000;
int adcWet              = 1400;

long lastManualPumpReqId = 0;
bool manualLed           = false;
bool manualFan           = false;
bool manualHeater        = false;
};

struct SensorState {
int rawSoilAdc          = 2000;
float moisture          = 50.0f;
float temperature       = 23.0f;
float airHumidity       = 50.0f;
float lightLux          = 1200.0f;
float ambientLux        = 1200.0f; // Fizik modunda Grow LED harici ortam isigi
bool waterOk            = true;

bool soilFault          = false;
bool tempFault          = false;
bool lightFault         = false;
bool anyFault           = false;
String faultDetail      = "";
};

struct ActuatorState {
bool pumpOn             = false;
bool ledOn              = false;
bool fanOn              = false;
bool heaterOn           = false;
};

struct ReadingRecord {
uint32_t epochSec;
float moisture;
float temperature;
float airHumidity;
float lightLux;
bool waterOk;
};

struct EventRecord {
uint32_t epochSec;
char eventType[32];
char detail[64];
};

// ============================================================================
// 5. GLOBAL NESNELER VE DURUM DEGISKENLERI
// ============================================================================
Adafruit_BME280 bme;
BH1750 lightMeter(0x23);
LiquidCrystal_I2C lcd(0x27, 20, 4);

bool bmeFound = false;
bool bhFound  = false;
unsigned long lastLcdMs = 0;

Settings cfg;
SensorState sens;
ActuatorState act;

// Halka tampon (R6 — 432 olcum + 48 olay = 480 kayit)
ReadingRecord readingQueue[READING_QUEUE_CAP];
int rqHead = 0, rqCount = 0;

EventRecord eventQueue[EVENT_QUEUE_CAP];
int eqHead = 0, eqCount = 0;

// Zamanlayicilar
unsigned long lastSensorMs        = 0;
unsigned long lastHeartbeatMs     = 0;
unsigned long lastLogMs           = 0;
unsigned long lastPrintMs         = 0;

unsigned long pumpStartedMs       = 0;
unsigned long pumpTargetMs        = 0;
unsigned long pumpLastStoppedMs   = 0;
unsigned long manualPumpLastMs    = 0;
bool pumpIsManualPulse            = false;

unsigned long lowLightSinceMs     = 0;
unsigned long dailyLightSec       = 0;
unsigned long lastLedAccumMs      = 0;
int lastLightDay                  = -1;

unsigned long manualClimateStartMs = 0;

// Demo / Test yardimcilari
bool fastDemoMode = false; // fast on -> 60s isik beklemesi 5s, 10dk log 10s, isitma 5x
int simHourOverride = -1;  // -1: gercek/NTP saat, 0..23: test saati
int physOverride = -1;     // -1: GPIO13 anahtarini izle, 0: kapali, 1: acik
bool wifiWasConnected = false;
bool prevFaultState = false;
bool prevWaterOk = true;

// Kapali-Cevrim Fizik Modeli (Odev 2, Sayfa 7 hidrolik & termal denklemleri)
// - Pompa: 16.5 mL/s, 700 mL saksi kapasitesi -> +2.357 %/s (5 s darbe = +11.8 %)
// - PTC Isitici: 20 W, %75 kayip -> 5 W net, m=0.072 kg, cp=1005 -> +0.0691 C/s (3 C = 43.4 s)
// - Sogutma Fani: 0.06 m3 hacim / 5.1 s yenileme zaman sabiti (oda = 23.0 C)
// - Grow LED: 10 W -> kanopi isigi +1200 lux (R4 kararinda ortam isigi kullanilir)
constexpr float PHYS_PUMP_RATE_PCT_S  = 2.357f;  // 16.5 / 700 * 100
constexpr float PHYS_EVAP_RATE_PCT_S  = 0.02f;   // Dogal kuruma (%/s)
constexpr float PHYS_HEAT_RATE_C_S    = 0.0691f; // 5.0 / (0.072 * 1005)
constexpr float PHYS_FAN_TAU_S        = 5.1f;    // Hava degisim zaman sabiti (s)
constexpr float PHYS_ROOM_TEMP_C      = 23.0f;   // Oda ortam sicakligi (C)
constexpr float PHYS_GROW_LED_LUX     = 1200.0f; // Grow LED lux katkisi

bool physInitialized     = false;
bool prevPhysEnabled     = false;
float physMoisture       = 57.0f;
float physTemp           = 23.0f;
float physAirHumidity    = 50.0f;
float lastRawMoisture    = 57.0f;
float lastRawTemp        = 23.0f;
float lastRawHum         = 50.0f;
unsigned long lastPhysMs = 0;

bool isPhysicsEnabled() {
if (physOverride == 0) return false;
if (physOverride == 1) return true;
return (digitalRead(PIN_PHYS_SWITCH) == LOW);
}

void stepPhysicsModel() {
unsigned long now = millis();
if (lastPhysMs == 0) {
lastPhysMs = now;
return;
}
float dt = (now - lastPhysMs) / 1000.0f;
lastPhysMs = now;
if (dt <= 0.0f || dt > 5.0f) return;

bool physOn = isPhysicsEnabled();
if (physOn != prevPhysEnabled) {
prevPhysEnabled = physOn;
if (physOn) {
physMoisture = sens.moisture;
physTemp = sens.temperature;
physAirHumidity = sens.airHumidity;
physInitialized = true;
Serial.println("[FIZIK] Kapali-cevrim fizik modeli ACIK (Odev 2 hidrolik/termal denklemler)");
} else {
Serial.println("[FIZIK] Kapali-cevrim fizik modeli KAPALI (saf surgu modu)");
}
}
if (!physOn || !physInitialized) return;

float speedMult = fastDemoMode ? 5.0f : 1.0f;

// 1) Hidrolik toprak nemi modeli (pompa acikken gercek zamanli +2.357 %/s)
if (!sens.soilFault) {
if (act.pumpOn && sens.waterOk) {
physMoisture += PHYS_PUMP_RATE_PCT_S * dt;
} else {
float evap = PHYS_EVAP_RATE_PCT_S * (physTemp > 26.0f ? 1.5f : 1.0f);
physMoisture -= evap * speedMult * dt;
}
physMoisture = constrain(physMoisture, 0.0f, 100.0f);
sens.moisture = physMoisture;
}

// 2) Termal hava sicakligi modeli (PTC +0.0691 C/s, Fan tau=5.1 s)
if (!sens.tempFault) {
if (act.heaterOn) {
physTemp += PHYS_HEAT_RATE_C_S * speedMult * dt;
} else if (act.fanOn) {
physTemp += ((PHYS_ROOM_TEMP_C - physTemp) / PHYS_FAN_TAU_S) * dt;
} else {
// Pasif ortam dengesi (cok yavas oda sicakligina suruklenme)
physTemp += ((PHYS_ROOM_TEMP_C - physTemp) / 600.0f) * dt;
}
physTemp = constrain(physTemp, -15.0f, 65.0f);
sens.temperature = physTemp;

// Bagil nem baglasimi
if (act.heaterOn) physAirHumidity -= 0.05f * speedMult * dt;
else if (act.pumpOn) physAirHumidity += 0.12f * dt;
else if (act.fanOn) physAirHumidity += ((50.0f - physAirHumidity) / 10.0f) * dt;
physAirHumidity = constrain(physAirHumidity, 10.0f, 95.0f);
sens.airHumidity = physAirHumidity;
}

// 3) Kanopi isigi: ortam isigi + Grow LED katkisi
if (!sens.lightFault) {
sens.lightLux = sens.ambientLux + (act.ledOn ? PHYS_GROW_LED_LUX : 0.0f);
}
}

// ============================================================================
// 6. YARDIMCI FONKSIYONLAR (Zaman, Kuyruk, Role Surucu)
// ============================================================================
uint32_t getCurrentEpoch() {
time_t now = time(nullptr);
if (now > 1700000000) return (uint32_t)now;
// NTP henuz gelmediyse sabit referans + millis()
return 1797159600UL + (millis() / 1000UL);
}

int getCurrentHour() {
if (simHourOverride >= 0 && simHourOverride <= 23) return simHourOverride;
time_t now = time(nullptr);
if (now > 1700000000) {
struct tm tmInfo;
localtime_r(&now, &tmInfo);
return tmInfo.tm_hour;
}
return 12; // NTP yoksa varsayilan gunduz saati (07:00-21:00 ici)
}

int getCurrentDayOfYear() {
time_t now = time(nullptr);
if (now > 1700000000) {
struct tm tmInfo;
localtime_r(&now, &tmInfo);
return tmInfo.tm_yday;
}
return 0;
}

String formatIso8601(uint32_t epochSec) {
time_t t = (time_t)epochSec;
struct tm tmInfo;
gmtime_r(&t, &tmInfo);
char buf[32];
snprintf(buf, sizeof(buf), "%04d-%02d-%02dT%02d:%02d:%02dZ",
tmInfo.tm_year + 1900, tmInfo.tm_mon + 1, tmInfo.tm_mday,
tmInfo.tm_hour, tmInfo.tm_min, tmInfo.tm_sec);
return String(buf);
}

void enqueueReading(const SensorState& s) {
int idx = (rqHead + rqCount) % READING_QUEUE_CAP;
if (rqCount == READING_QUEUE_CAP) {
// Halka tampon: en eski kaydin uzerine yaz
rqHead = (rqHead + 1) % READING_QUEUE_CAP;
} else {
rqCount++;
}
readingQueue[idx] = {
getCurrentEpoch(),
s.soilFault ? NAN : s.moisture,
s.tempFault ? NAN : s.temperature,
s.tempFault ? NAN : s.airHumidity,
s.lightFault ? NAN : s.lightLux,
s.waterOk
};
}

void enqueueEvent(const char* eventType, const char* detail) {
int idx = (eqHead + eqCount) % EVENT_QUEUE_CAP;
if (eqCount == EVENT_QUEUE_CAP) {
eqHead = (eqHead + 1) % EVENT_QUEUE_CAP;
} else {
eqCount++;
}
eventQueue[idx].epochSec = getCurrentEpoch();
strncpy(eventQueue[idx].eventType, eventType, sizeof(eventQueue[idx].eventType) - 1);
eventQueue[idx].eventType[sizeof(eventQueue[idx].eventType) - 1] = '\0';
strncpy(eventQueue[idx].detail, detail, sizeof(eventQueue[idx].detail) - 1);
eventQueue[idx].detail[sizeof(eventQueue[idx].detail) - 1] = '\0';

Serial.printf("[OLAY] %s | %s\n", eventType, detail);
}

// Donanim cikis katmani — son guvenlik kilidi (F4, R2, R5, R8)
void applyRelaysSafe() {
// 1) Su bos veya toprak sensor hatasi -> pompa KESINLIKLE KAPALI
if (!sens.waterOk || sens.soilFault) {
act.pumpOn = false;
}
// 2) Sicaklik hatasi veya >=35 C -> isitici KESINLIKLE KAPALI
float cutoff = min(cfg.heaterCutoffTemp, HARD_HEATER_CUTOFF_C);
if (sens.tempFault || sens.temperature >= cutoff) {
if (act.heaterOn) {
act.heaterOn = false;
enqueueEvent("heater_cutoff", "Sicaklik >=35C veya sensor hatasi: isitici kilitlendi");
}
}
// 3) Fan ve isitici karsilikli dislama (R5 / K5)
if (act.fanOn && act.heaterOn) {
act.heaterOn = false;
}

digitalWrite(PIN_RELAY_PUMP,   act.pumpOn   ? RELAY_ON : RELAY_OFF);
digitalWrite(PIN_RELAY_LED,    act.ledOn    ? RELAY_ON : RELAY_OFF);
digitalWrite(PIN_RELAY_FAN,    act.fanOn    ? RELAY_ON : RELAY_OFF);
digitalWrite(PIN_RELAY_HEATER, act.heaterOn ? RELAY_ON : RELAY_OFF);
}

void stopPump(const char* reasonEvent, const char* detail) {
if (!act.pumpOn) return;
act.pumpOn = false;
pumpLastStoppedMs = millis();
applyRelaysSafe();
enqueueEvent(reasonEvent, detail);
}

void startPump(unsigned long durationMs, bool isManual) {
if (!sens.waterOk) {
enqueueEvent("pump_blocked_empty", "Su haznesi bos: pompa 0ms kilitli");
return;
}
if (sens.soilFault) {
enqueueEvent("sensor_fault", "Toprak nem sensor hatasi: pompa baslatilmadi");
return;
}
unsigned long hardMaxMs = (unsigned long)(min(cfg.maxPumpSec, HARD_MAX_PUMP_SEC) * 1000.0f);
if (durationMs > hardMaxMs) durationMs = hardMaxMs;

act.pumpOn = true;
pumpStartedMs = millis();
pumpTargetMs = durationMs;
pumpIsManualPulse = isManual;
if (isManual) manualPumpLastMs = millis();
applyRelaysSafe();

char msg[64];
snprintf(msg, sizeof(msg), "%s sulama basladi (maks %.1fs)", isManual ? "Manuel" : "Otomatik", durationMs / 1000.0f);
enqueueEvent("pump_start", msg);
}

// ============================================================================
// 7. F1 & F2 — SENSOR OKUMA, KALIBRASYON VE HATA FILTRESI (R1, R2)
// ============================================================================
void readSensors() {
// Su seviye anahtari (GPIO27 INPUT_PULLUP: LOW=Dolu, HIGH=Bos)
sens.waterOk = (digitalRead(PIN_WATER_SWITCH) == LOW);

bool physOn = isPhysicsEnabled();

// U5 Toprak nemi (GPIO34 ADC1)
sens.rawSoilAdc = analogRead(PIN_SOIL_ADC);
sens.soilFault = (sens.rawSoilAdc < 200 || sens.rawSoilAdc > 3900);
if (!sens.soilFault) {
float denom = (float)(cfg.adcDry - cfg.adcWet);
if (fabsf(denom) < 10.0f) denom = 1600.0f;
float rawMoisture = constrain(((float)(cfg.adcDry - sens.rawSoilAdc) / denom) * 100.0f, 0.0f, 100.0f);
if (!physOn) {
sens.moisture = rawMoisture;
lastRawMoisture = rawMoisture;
} else {
if (!physInitialized || fabsf(rawMoisture - lastRawMoisture) >= 2.0f) {
physMoisture = rawMoisture;
lastRawMoisture = rawMoisture;
if (physInitialized) {
Serial.printf("[FIZIK] Toprak nem surgu degisti -> %.1f%%\n", physMoisture);
}
}
sens.moisture = physMoisture;
}
}

// U3 BME280 (I2C 0x76)
if (bmeFound) {
float t = bme.readTemperature();
float h = bme.readHumidity();
if (isnan(t) || t < -10.0f || t > 60.0f) {
sens.tempFault = true;
} else {
sens.tempFault = false;
float rawHum = isnan(h) ? sens.airHumidity : constrain(h, 0.0f, 100.0f);
if (!physOn) {
sens.temperature = t;
sens.airHumidity = rawHum;
lastRawTemp = t;
lastRawHum = rawHum;
} else {
if (!physInitialized || fabsf(t - lastRawTemp) >= 0.4f) {
physTemp = t;
lastRawTemp = t;
if (physInitialized) {
Serial.printf("[FIZIK] BME280 sicaklik surgu degisti -> %.1f C\n", physTemp);
}
}
if (!physInitialized || fabsf(rawHum - lastRawHum) >= 2.0f) {
physAirHumidity = rawHum;
lastRawHum = rawHum;
}
sens.temperature = physTemp;
sens.airHumidity = physAirHumidity;
}
}
} else {
sens.tempFault = true;
}

// U4 BH1750 (I2C 0x23)
if (bhFound) {
float lx = lightMeter.readLightLevel();
if (isnan(lx) || lx < 0.0f || lx > 100000.0f) {
sens.lightFault = true;
} else {
sens.lightFault = false;
sens.ambientLux = lx;
sens.lightLux = physOn ? (lx + (act.ledOn ? PHYS_GROW_LED_LUX : 0.0f)) : lx;
}
} else {
sens.lightFault = true;
}

if (physOn && !physInitialized && !sens.soilFault && !sens.tempFault) {
physInitialized = true;
prevPhysEnabled = true;
}

// Hata ozeti (R2)
sens.anyFault = sens.soilFault || sens.tempFault || sens.lightFault;
sens.faultDetail = "";
if (sens.soilFault)  sens.faultDetail += "ToprakADC(" + String(sens.rawSoilAdc) + ") ";
if (sens.tempFault)  sens.faultDetail += "BME280 ";
if (sens.lightFault) sens.faultDetail += "BH1750 ";
sens.faultDetail.trim();

if (sens.anyFault && !prevFaultState) {
enqueueEvent("sensor_fault", sens.faultDetail.c_str());
} else if (!sens.anyFault && prevFaultState) {
enqueueEvent("sensor_recovered", "Tum sensorler normale dondu");
}
prevFaultState = sens.anyFault;

if (!sens.waterOk && prevWaterOk) {
enqueueEvent("pump_blocked_empty", "Su haznesi bosaldi");
}
prevWaterOk = sens.waterOk;
}

// ============================================================================
// 8. F3 & F4 — YEREL OTOMASYON VE GUVENLIK MOTORU (R3, R4, R5, R8)
// ============================================================================
void checkFastSafetyLocks() {
unsigned long now = millis();
// Su seviyesi anlik kontrol (0 ms pompa kesme — R8)
sens.waterOk = (digitalRead(PIN_WATER_SWITCH) == LOW);
if (!sens.waterOk && act.pumpOn) {
stopPump("pump_blocked_empty", "Su bosaldi: pompa aninda durduruldu");
}
// Pompa sure asimi kontrolu (<= 5.0 s — R8)
if (act.pumpOn && (now - pumpStartedMs >= pumpTargetMs)) {
stopPump(pumpIsManualPulse ? "pump_stop" : "pump_timeout",
pumpIsManualPulse ? "Manuel 3s sulama tamamlandi" : "Maks pompa suresi doldu");
}
// Gunluk isik suresi sayaci (R4)
int today = getCurrentDayOfYear();
if (lastLightDay != today) {
lastLightDay = today;
dailyLightSec = 0;
}
if (now - lastLedAccumMs >= 1000) {
unsigned long dtSec = (now - lastLedAccumMs) / 1000;
lastLedAccumMs += dtSec * 1000;
if (act.ledOn) dailyLightSec += dtSec;
}
// Manuel fan/isitici 10 dk zaman asimi (Ergonomi)
if (cfg.manualMode && (cfg.manualFan || cfg.manualHeater) && manualClimateStartMs > 0) {
if (now - manualClimateStartMs >= MANUAL_CLIMATE_TIMEOUT) {
cfg.manualMode = false;
cfg.manualFan = false;
cfg.manualHeater = false;
manualClimateStartMs = 0;
enqueueEvent("manual_timeout_auto_revert", "Manuel iklim 10 dk doldu -> AUTO");
}
}
}

void runAutomation() {
unsigned long now = millis();

// --- 1) SULAMA (R3, R8) ---
if (act.pumpOn) {
if (!pumpIsManualPulse && !sens.soilFault && sens.moisture >= cfg.moistureStop) {
stopPump("pump_stop", "Ust nem esigine (%40) ulasildi");
}
} else if (!cfg.manualMode) {
bool soakOk = (pumpLastStoppedMs == 0) || (now - pumpLastStoppedMs >= PUMP_SOAK_WAIT_MS);
if (!sens.soilFault && sens.waterOk && soakOk && sens.moisture < cfg.moistureStart) {
unsigned long durMs = (unsigned long)(min(cfg.maxPumpSec, HARD_MAX_PUMP_SEC) * 1000.0f);
startPump(durMs, false);
}
}

// --- 2) AYDINLATMA — GROW LED (R4) ---
unsigned long maxDailySec = (unsigned long)cfg.maxLightHours * 3600UL;
bool limitReached = (dailyLightSec >= maxDailySec);
bool prevLed = act.ledOn;

if (limitReached) {
act.ledOn = false;
if (prevLed) enqueueEvent("led_daily_limit", "Gunluk 14 saat limiti doldu");
} else if (cfg.manualMode) {
act.ledOn = cfg.manualLed;
} else if (!sens.lightFault) {
int hr = getCurrentHour();
bool inWindow = (hr >= cfg.lightStartHour && hr < cfg.lightEndHour);
unsigned long persistMs = fastDemoMode ? 5000UL : 60000UL; // R4: 60 s

if (!inWindow) {
act.ledOn = false;
lowLightSinceMs = 0;
} else if (sens.ambientLux < cfg.lightThreshold) {
if (lowLightSinceMs == 0) lowLightSinceMs = now;
if (now - lowLightSinceMs >= persistMs) {
act.ledOn = true;
}
} else if (sens.ambientLux >= cfg.lightThreshold + 100.0f) {
act.ledOn = false;
lowLightSinceMs = 0;
}
}
if (act.ledOn != prevLed && !limitReached) {
enqueueEvent(act.ledOn ? "led_on" : "led_off", act.ledOn ? "Grow LED acildi" : "Grow LED kapandi");
}

// --- 3) IKLIMLENDIRME — FAN & PTC ISITICI (R5, R8) ---
bool prevFan = act.fanOn;
bool prevHeater = act.heaterOn;
float cutoff = min(cfg.heaterCutoffTemp, HARD_HEATER_CUTOFF_C);

if (sens.tempFault) {
act.heaterOn = false;
act.fanOn = false;
} else if (cfg.manualMode) {
act.fanOn = cfg.manualFan;
act.heaterOn = (!cfg.manualFan) && cfg.manualHeater && (sens.temperature < cutoff);
} else {
// Sogutma fani histerezisi (>28 ac, <=25 kapa)
if (!act.fanOn && sens.temperature > cfg.tempCoolStart) {
act.fanOn = true;
act.heaterOn = false;
} else if (act.fanOn && sens.temperature <= cfg.tempCoolStop) {
act.fanOn = false;
}

// PTC isitici histerezisi (<18 ac, >=21 kapa, >=35 kilit)
if (sens.temperature >= cutoff) {
act.heaterOn = false;
} else if (!act.fanOn) {
if (!act.heaterOn && sens.temperature < cfg.tempHeatStart) {
act.heaterOn = true;
} else if (act.heaterOn && sens.temperature >= cfg.tempHeatStop) {
act.heaterOn = false;
}
}
}

if (act.fanOn != prevFan) {
enqueueEvent(act.fanOn ? "fan_on" : "fan_off", act.fanOn ? "Sogutma fani acildi" : "Sogutma fani kapandi");
}
if (act.heaterOn != prevHeater) {
enqueueEvent(act.heaterOn ? "heater_on" : "heater_off", act.heaterOn ? "PTC isitici acildi" : "PTC isitici kapandi");
}

applyRelaysSafe();
}

// ============================================================================
// 9. F6 — WI-FI YONETIMI & SUPABASE HTTPS RPC SENKRONIZASYONU (R6, R7, H5)
// ============================================================================
bool isWifiAllowedBySwitch() {
return (digitalRead(PIN_WIFI_TEST) == LOW);
}

void handleWifiConnection() {
bool allowed = isWifiAllowedBySwitch();
if (!allowed) {
if (WiFi.status() == WL_CONNECTED) {
WiFi.disconnect(true);
Serial.println("[WI-FI] Test anahtari KAPALI -> Cevrimdisi mod (R6 yerel otomasyon devam)");
}
wifiWasConnected = false;
return;
}

if (WiFi.status() != WL_CONNECTED) {
static unsigned long lastRetryMs = 0;
if (millis() - lastRetryMs > 5000) {
lastRetryMs = millis();
Serial.println("[WI-FI] Wokwi-GUEST agina baglaniliyor...");
WiFi.begin(WIFI_SSID, WIFI_PASSWORD, 6);
}
wifiWasConnected = false;
} else if (!wifiWasConnected) {
wifiWasConnected = true;
Serial.print("[WI-FI] Baglandi! IP: ");
Serial.println(WiFi.localIP());
configTime(3 * 3600, 0, "pool.ntp.org", "time.nist.gov"); // UTC+3 Turkiye
enqueueEvent("wifi_reconnected", "Wi-Fi geri geldi; yerel kuyruk aktariliyor");
}
}

#if SUPABASE_ENABLED
#include "plantcare_cloud.h"
#endif

// ============================================================================
// 10. CANLI LCD EKRAN (20x4 I2C 0x27) & SERI MONITOR KOMUTLARI
// ============================================================================
void lcdPrintRow(uint8_t row, const char* text) {
char buf[21];
snprintf(buf, sizeof(buf), "%-20.20s", text);
lcd.setCursor(0, row);
lcd.print(buf);
}

void updateLcd() {
char line[24];

// Satir 0: Toprak Nemi + Su Deposu
if (sens.soilFault) {
snprintf(line, sizeof(line), "Nem:HATA!  Su:%-4s", sens.waterOk ? "DOLU" : "BOS!");
} else {
snprintf(line, sizeof(line), "Nem:%4.1f%%  Su:%-4s", sens.moisture, sens.waterOk ? "DOLU" : "BOS!");
}
lcdPrintRow(0, line);

// Satir 1: Sicaklik + Bagil Nem
if (sens.tempFault) {
snprintf(line, sizeof(line), "Sic:HATA!  RH:--%%");
} else {
snprintf(line, sizeof(line), "Sic:%4.1fC  RH:%2.0f%%", sens.temperature, sens.airHumidity);
}
lcdPrintRow(1, line);

// Satir 2: Isik + Mod + Fizik
if (sens.lightFault) {
snprintf(line, sizeof(line), "Isik:HATA! %s %s",
cfg.manualMode ? "MAN" : "OTO",
isPhysicsEnabled() ? "FZK" : "SRG");
} else {
snprintf(line, sizeof(line), "Isik:%4.0flx %s %s",
sens.lightLux,
cfg.manualMode ? "MAN" : "OTO",
isPhysicsEnabled() ? "FZK" : "SRG");
}
lcdPrintRow(2, line);

// Satir 3: Role Durumlari / Geri Sayim / Hata Uyarisi
if (sens.anyFault) {
snprintf(line, sizeof(line), "!HATA:%-14s", sens.faultDetail.c_str());
} else if (!sens.waterOk) {
snprintf(line, sizeof(line), "SU BOS! F:%s H:%s L:%s",
act.fanOn ? "AC" : "--",
act.heaterOn ? "AC" : "--",
act.ledOn ? "AC" : "--");
} else {
char pStr[5], lStr[5];
if (act.pumpOn) {
snprintf(pStr, sizeof(pStr), "AC");
} else if (!cfg.manualMode && sens.moisture < cfg.moistureStart && pumpLastStoppedMs > 0 && (millis() - pumpLastStoppedMs < PUMP_SOAK_WAIT_MS)) {
int rem = (int)((PUMP_SOAK_WAIT_MS - (millis() - pumpLastStoppedMs)) / 1000) + 1;
snprintf(pStr, sizeof(pStr), "%ds", rem);
} else {
snprintf(pStr, sizeof(pStr), "--");
}

if (act.ledOn) {
snprintf(lStr, sizeof(lStr), "AC");
} else if (!cfg.manualMode && lowLightSinceMs > 0) {
unsigned long persistMs = fastDemoMode ? 5000UL : 60000UL;
unsigned long elap = millis() - lowLightSinceMs;
int rem = (elap < persistMs) ? (int)((persistMs - elap) / 1000) + 1 : 0;
snprintf(lStr, sizeof(lStr), "%ds", rem);
} else {
snprintf(lStr, sizeof(lStr), "--");
}

snprintf(line, sizeof(line), "P:%-3sL:%-3sF:%-2s H:%-2s",
pStr, lStr,
act.fanOn ? "AC" : "--",
act.heaterOn ? "AC" : "--");
}
lcdPrintRow(3, line);
}

void printStatus() {
Serial.println("------------------------------------------------------------");
Serial.printf("Mod: %s | Fizik: %s | Saat: %02d:00 (%s) | Wi-Fi: %s | Kuyruk: %d+%d\n",
cfg.manualMode ? "MANUEL" : "OTOMATIK",
isPhysicsEnabled() ? "ACIK" : "KAPALI",
getCurrentHour(),
simHourOverride >= 0 ? "TEST" : "NTP",
(WiFi.status() == WL_CONNECTED) ? "ONLINE" : "OFFLINE",
rqCount, eqCount);
Serial.printf("Toprak Nem: %.1f%% (ADC=%d%s) | Su Haznesi: %s\n",
sens.moisture, sens.rawSoilAdc,
sens.soilFault ? " HATA!" : "",
sens.waterOk ? "DOLU" : "BOS!");
Serial.printf("BME280: %.1f C, %.0f%% RH%s | BH1750: %.0f lux (ortam %.0f)%s\n",
sens.temperature, sens.airHumidity,
sens.tempFault ? " HATA!" : "",
sens.lightLux, sens.ambientLux,
sens.lightFault ? " HATA!" : "");
Serial.printf("Roleler -> Pompa:%s | GrowLED:%s | Fan:%s | Isitici:%s\n",
act.pumpOn ? "ACIK" : "kapali",
act.ledOn ? "ACIK" : "kapali",
act.fanOn ? "ACIK" : "kapali",
act.heaterOn ? "ACIK" : "kapali");
if (sens.anyFault) {
Serial.printf("!!! SENSOR HATA KILIDI AKTIF: %s\n", sens.faultDetail.c_str());
}
Serial.println("------------------------------------------------------------");
}

void handleSerialCommands() {
if (!Serial.available()) return;
String cmd = Serial.readStringUntil('\n');
cmd.trim();
cmd.toLowerCase();
if (cmd.length() == 0) return;

if (cmd == "help") {
Serial.println("Komutlar: status | phys on/off/switch | fast on/off | mode auto/manual | pump | led/fan/heater on/off | hour 14/23/auto | inject temp 30 | inject moist 22 | set moist 30 40");
} else if (cmd == "phys on" || cmd == "phys off" || cmd == "phys switch") {
if (cmd == "phys on") physOverride = 1;
else if (cmd == "phys off") physOverride = 0;
else physOverride = -1;
Serial.printf("[FIZIK] Mod -> %s\n", isPhysicsEnabled() ? "ACIK (Kapali-Cevrim)" : "KAPALI (Saf Surgu)");
} else if (cmd.startsWith("inject temp ")) {
float v = cmd.substring(12).toFloat();
physOverride = 1;
physInitialized = true;
physTemp = constrain(v, -15.0f, 65.0f);
sens.temperature = physTemp;
Serial.printf("[TEST] Sicaklik enjekte edildi -> %.1f C\n", physTemp);
runAutomation();
printStatus();
} else if (cmd.startsWith("inject moist ")) {
float v = cmd.substring(13).toFloat();
physOverride = 1;
physInitialized = true;
physMoisture = constrain(v, 0.0f, 100.0f);
sens.moisture = physMoisture;
Serial.printf("[TEST] Toprak nemi enjekte edildi -> %.1f%%\n", physMoisture);
runAutomation();
printStatus();
} else if (cmd == "status") {
printStatus();
} else if (cmd == "mode auto") {
cfg.manualMode = false;
cfg.manualFan = false;
cfg.manualHeater = false;
enqueueEvent("settings_applied", "Mod: OTOMATIK");
} else if (cmd == "mode manual") {
cfg.manualMode = true;
enqueueEvent("settings_applied", "Mod: MANUEL");
} else if (cmd == "pump") {
if (manualPumpLastMs == 0 || millis() - manualPumpLastMs >= MANUAL_PUMP_COOLDOWN) {
startPump(MANUAL_PUMP_MS, true);
} else {
unsigned long rem = (MANUAL_PUMP_COOLDOWN - (millis() - manualPumpLastMs)) / 1000;
Serial.printf("[KILIT] Manuel sulama bekleme suresi: %lu s kaldi\n", rem);
}
} else if (cmd == "led on" || cmd == "led off") {
cfg.manualMode = true;
cfg.manualLed = (cmd == "led on");
runAutomation();
} else if (cmd == "fan on" || cmd == "fan off") {
cfg.manualMode = true;
cfg.manualFan = (cmd == "fan on");
if (cfg.manualFan) cfg.manualHeater = false;
manualClimateStartMs = millis();
runAutomation();
} else if (cmd == "heater on" || cmd == "heater off") {
cfg.manualMode = true;
cfg.manualHeater = (cmd == "heater on");
if (cfg.manualHeater) cfg.manualFan = false;
manualClimateStartMs = millis();
runAutomation();
} else if (cmd.startsWith("hour ")) {
String arg = cmd.substring(5);
if (arg == "auto") simHourOverride = -1;
else simHourOverride = constrain(arg.toInt(), 0, 23);
Serial.printf("[SAAT] Aktif saat -> %02d:00\n", getCurrentHour());
} else if (cmd == "fast on" || cmd == "fast off") {
fastDemoMode = (cmd == "fast on");
Serial.printf("[DEMO] Hizli test modu: %s (isik bekleme=%ds, log=%ds)\n",
fastDemoMode ? "ACIK" : "KAPALI",
fastDemoMode ? 5 : 60,
fastDemoMode ? 10 : 600);
} else if (cmd.startsWith("set moist ")) {
float s1 = 30, s2 = 40;
if (sscanf(cmd.c_str(), "set moist %f %f", &s1, &s2) == 2 && s2 > s1) {
cfg.moistureStart = s1;
cfg.moistureStop = s2;
enqueueEvent("settings_applied", "Nem esikleri guncellendi");
}
} else {
Serial.println("Bilinmeyen komut. 'help' yazin.");
}
}

// ============================================================================
// 11. SETUP & LOOP
// ============================================================================
void setup() {
Serial.begin(115200);
delay(200);
Serial.println("\n============================================================");
Serial.println(" Akilli IoT Bitki Bakim Sistemi (Takim 24 — Odev 2 Firmware)");
Serial.println("============================================================");

// Aktif-LOW role pinlerini acilista guvenli KAPALI baslat
digitalWrite(PIN_RELAY_PUMP,   RELAY_OFF);
digitalWrite(PIN_RELAY_LED,    RELAY_OFF);
digitalWrite(PIN_RELAY_FAN,    RELAY_OFF);
digitalWrite(PIN_RELAY_HEATER, RELAY_OFF);
pinMode(PIN_RELAY_PUMP,   OUTPUT);
pinMode(PIN_RELAY_LED,    OUTPUT);
pinMode(PIN_RELAY_FAN,    OUTPUT);
pinMode(PIN_RELAY_HEATER, OUTPUT);

pinMode(PIN_WATER_SWITCH, INPUT_PULLUP);
pinMode(PIN_WIFI_TEST,    INPUT_PULLUP);
pinMode(PIN_PHYS_SWITCH,  INPUT_PULLUP);
analogReadResolution(12); // 0..4095

// I2C hatti (K3 onlemi: Wire.setTimeOut)
Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
Wire.setTimeOut(50);

// I2C cihaz taramasi (0x23 BH1750, 0x27 LCD, 0x76 BME280)
Serial.print("[I2C] Bulunan adresler:");
for (uint8_t addr = 1; addr < 127; addr++) {
Wire.beginTransmission(addr);
if (Wire.endTransmission() == 0) {
Serial.printf(" 0x%02X", addr);
}
}
Serial.println();

// Canli 20x4 I2C LCD ekranini baslat (0x27)
lcd.init();
lcd.backlight();
lcd.clear();
lcdPrintRow(0, "Akilli Bitki Bakim");
lcdPrintRow(1, "Takim 24 Hazir!");

bmeFound = bme.begin(0x76);
Serial.printf("[I2C] BME280 (0x76): %s\n", bmeFound ? "OK" : "BULUNAMADI!");

bhFound = lightMeter.begin(BH1750::CONTINUOUS_HIGH_RES_MODE, 0x23);
Serial.printf("[I2C] BH1750 (0x23): %s\n", bhFound ? "OK" : "BULUNAMADI!");

WiFi.mode(WIFI_STA);
if (isWifiAllowedBySwitch()) {
WiFi.begin(WIFI_SSID, WIFI_PASSWORD, 6);
}

lastLedAccumMs = millis();
readSensors();
runAutomation();
updateLcd();
printStatus();
Serial.println("Test icin Seri Monitore 'help' yazabilirsiniz. (Supabase: "
#if SUPABASE_ENABLED
"AKTIF)"
#else
"HAZIR / PASIF — SUPABASE_ENABLED=false)"
#endif
);
}

void loop() {
unsigned long now = millis();

// 0) Kapali-cevrim fizik modeli integrasyonu (aciksa 200 ms adimla)
static unsigned long lastPhysTick = 0;
if (now - lastPhysTick >= 200) {
lastPhysTick = now;
stepPhysicsModel();
}

// 1) Anlik guvenlik kilitleri (0 ms su bos, <=5s pompa, 10 dk manuel timeout)
checkFastSafetyLocks();

// 2) Seri monitor test komutlari
handleSerialCommands();

// 3) 2 s periyotlu sensor okuma ve yerel otomasyon (F2, F3, F4)
if (now - lastSensorMs >= SENSOR_PERIOD_MS) {
lastSensorMs = now;
readSensors();
runAutomation();
}

// 3b) 500 ms periyotlu canli LCD guncellemesi (devre uzerinde anlik takip)
if (now - lastLcdMs >= 500) {
lastLcdMs = now;
updateLcd();
}

// 4) Periyodik durum yazdirma (6 s)
if (now - lastPrintMs >= 6000) {
lastPrintMs = now;
printStatus();
}

// 5) Periyodik gecmis kaydi kuyruga ekleme (R6: 10 dk normal / 10 s demo)
unsigned long logPeriod = fastDemoMode ? LOG_PERIOD_FAST_MS : LOG_PERIOD_NORMAL_MS;
if (now - lastLogMs >= logPeriod) {
lastLogMs = now;
enqueueReading(sens);
Serial.printf("[KUYRUK] Olcum kaydedildi (tampon: %d/%d)\n", rqCount, READING_QUEUE_CAP);
}

// 6) Wi-Fi ve Supabase bulut senkronizasyonu (F6, R6, R7)
handleWifiConnection();
#if SUPABASE_ENABLED
serviceSupabaseCloud();
#endif

delay(20);
}