#pragma once
// Included after the existing firmware globals and local Wi-Fi helpers.
// Only the Arduino loop reads/writes sensors, queues, settings, and relays.
// HTTPS runs on a worker task, so slow DNS/TLS cannot pause local safety checks.
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/task.h>
#include <new>
#include <sys/time.h>

enum class CloudKind { Heartbeat, Readings, Events };
struct CloudJob {
  CloudKind kind;
  String body;
  String response;
  int64_t serverEpoch = 0;
  int status = -1;
  int batch = 0;
  int head = 0;
};
static QueueHandle_t cloudRequests = nullptr, cloudResponses = nullptr;
static bool cloudPending = false;
static unsigned long cloudRetryAt = 0, cloudLastAcceptedMs = 0;
static bool cloudPumpBaseline = false, cloudPreferEvents = true;
static int64_t cloudLastPumpRequest = 0;

// Postgres serializes timestamptz in UTC. Fail closed on malformed timestamps.
static int64_t cloudUtcEpoch(const char* text) {
  if (!text) return 0;
  int y, m, d, hh, mm, ss, pos = 0;
  if (sscanf(text, "%d-%d-%dT%d:%d:%d%n", &y,&m,&d,&hh,&mm,&ss,&pos) != 6 ||
      y < 2020 || m < 1 || m > 12 || d < 1 || d > 31 || hh > 23 || mm > 59 || ss > 59) return 0;
  const char* suffix = text + pos;
  if (*suffix == '.') { suffix++; while (*suffix >= '0' && *suffix <= '9') suffix++; }
  if (strcmp(suffix, "Z") && strcmp(suffix, "+00:00")) return 0;
  y -= m <= 2;
  const int era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yo = y - era * 400;
  const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
  const unsigned doe = yo * 365 + yo / 4 - yo / 100 + doy;
  return (int64_t(era) * 146097 + doe - 719468) * 86400 + hh * 3600 + mm * 60 + ss;
}

static void cloudWorker(void*) {
#if PLANTCARE_LOCAL_GATEWAY_ENABLED
  // Development simulation only, through Wokwi's private in-process gateway.
  // No cleartext traffic may be routed to an external host.
  WiFiClient transport;
  const String endpoint = PLANTCARE_LOCAL_GATEWAY_URL;
  if (endpoint != "http://host.wokwi.internal:4149") {
    Serial.println("[CLOUD] Invalid local gateway; refusing connection");
    vTaskDelete(nullptr);
    return;
  }
#else
  WiFiClientSecure tls;
  tls.setCACert(PLANTCARE_ROOT_CA_PEM);
  tls.setHandshakeTimeout(6);
  WiFiClientSecure& transport = tls;
  const String endpoint = SUPABASE_URL;
#endif
  HTTPClient http;
  http.setReuse(true);
  http.setConnectTimeout(6000);
  http.setTimeout(6000);
  const char* responseHeaders[] = {"Date"};
  http.collectHeaders(responseHeaders, 1);
  for (;;) {
    CloudJob* job = nullptr;
    if (xQueueReceive(cloudRequests, &job, portMAX_DELAY) != pdTRUE) continue;
    if (WiFi.status() == WL_CONNECTED) {
      const char* rpc = job->kind == CloudKind::Heartbeat ? "device_heartbeat_and_get_settings" :
        job->kind == CloudKind::Readings ? "device_ingest_readings" : "device_ingest_events";
      if (http.begin(transport, endpoint + "/rest/v1/rpc/" + rpc)) {
        http.addHeader("Content-Type", "application/json");
#if PLANTCARE_LOCAL_GATEWAY_ENABLED
        http.addHeader("X-PlantCare-Gateway", PLANTCARE_GATEWAY_TOKEN);
#else
        http.addHeader("apikey", SUPABASE_ANON);
        http.addHeader("Authorization", String("Bearer ") + SUPABASE_ANON);
#endif
        job->status = http.POST(job->body);
        if (job->status == 200) {
          struct tm serverTime = {};
          const String date = http.header("Date");
          if (strptime(date.c_str(), "%a, %d %b %Y %H:%M:%S GMT", &serverTime)) {
            char iso[32];
            strftime(iso, sizeof(iso), "%Y-%m-%dT%H:%M:%SZ", &serverTime);
            job->serverEpoch = cloudUtcEpoch(iso);
          }
        }
#if !PLANTCARE_LOCAL_GATEWAY_ENABLED
        if (job->status < 0) {
          char tlsError[120] = {};
          const int tlsCode = tls.lastError(tlsError, sizeof(tlsError));
          Serial.printf("[CLOUD] TLS/connect diagnostic %d: %s\n", tlsCode, tlsError);
        }
#endif
        if (job->status == 200 && http.getSize() <= 16384) job->response = http.getString();
        else if (job->status == 200) job->status = -2;
        http.end();
        if (job->status != 200) transport.stop();
      }
    }
    xQueueSend(cloudResponses, &job, portMAX_DELAY);
  }
}

static void cloudApplySettings(const String& response, int64_t serverEpoch) {
  JsonDocument s;
  if (deserializeJson(s, response) != DeserializationError::Ok || !s.is<JsonObject>() || !s["mode"].is<const char*>()) return;
  // Hardware uses NTP; a simulator running below real-time drifts between NTP
  // polls. A verified HTTPS response (or its authenticated loopback bridge)
  // supplies an authoritative UTC anchor without changing monotonic timers.
  if (serverEpoch >= 1700000000 && serverEpoch < 4102444800LL &&
      llabs(serverEpoch - int64_t(time(nullptr))) > 2) {
    const struct timeval corrected = {time_t(serverEpoch), 0};
    settimeofday(&corrected, nullptr);
  }
  const unsigned long nowMs = millis();
  const int64_t epoch = int64_t(time(nullptr));
  const bool reconnect = cloudLastAcceptedMs && nowMs - cloudLastAcceptedMs >= 20000;
  cfg.manualMode = (String(s["mode"] | "auto") == "manual");
  cfg.moistureStart = s["moisture_start"] | cfg.moistureStart;
  cfg.moistureStop = s["moisture_stop"] | cfg.moistureStop;
  cfg.maxPumpSec = min((float)(s["max_pump_sec"] | cfg.maxPumpSec), HARD_MAX_PUMP_SEC);
  cfg.lightThreshold = s["light_threshold"] | cfg.lightThreshold;
  cfg.lightStartHour = s["light_start_hour"] | cfg.lightStartHour;
  cfg.lightEndHour = s["light_end_hour"] | cfg.lightEndHour;
  cfg.maxLightHours = min((int)(s["max_light_hours"] | cfg.maxLightHours), 14);
  cfg.tempCoolStart = s["temp_cool_start"] | cfg.tempCoolStart;
  cfg.tempCoolStop = s["temp_cool_stop"] | cfg.tempCoolStop;
  cfg.tempHeatStart = s["temp_heat_start"] | cfg.tempHeatStart;
  cfg.tempHeatStop = s["temp_heat_stop"] | cfg.tempHeatStop;
  cfg.heaterCutoffTemp = min((float)(s["heater_cutoff_temp"] | cfg.heaterCutoffTemp), HARD_HEATER_CUTOFF_C);
  cfg.adcDry = s["adc_dry"] | cfg.adcDry;
  cfg.adcWet = s["adc_wet"] | cfg.adcWet;
  cfg.manualLed = s["manual_led"] | false;
  bool fan = s["manual_fan"] | false, heater = s["manual_heater"] | false;
  const int64_t climateAt = cloudUtcEpoch(s["manual_climate_updated_at"] | (const char*)nullptr);
  const int64_t climateAge = epoch - climateAt;
  if ((fan || heater) && (climateAt <= 0 || climateAge < -5 || climateAge >= 600)) {
    // The old firmware restarted its 10-minute timer when stale flags returned.
    // Respect the existing server timestamp instead, including across reboots.
    cfg.manualMode = false;
    fan = heater = false;
    manualClimateStartMs = 0;
  } else if (fan || heater) {
    manualClimateStartMs = nowMs - (unsigned long)(max(int64_t(0), climateAge) * 1000);
    if (!manualClimateStartMs) manualClimateStartMs = 1;
  } else {
    manualClimateStartMs = 0;
  }
  cfg.manualFan = fan;
  cfg.manualHeater = heater && !fan;

  const int64_t request = s["manual_pump_req_id"] | int64_t(0);
  const int64_t settingsAt = cloudUtcEpoch(s["updated_at"] | (const char*)nullptr);
  if (!cloudPumpBaseline || reconnect) {
    // Establish a baseline; historical pulses must never replay after boot/offline.
    cloudPumpBaseline = true;
    cloudLastPumpRequest = request;
  } else if (request > cloudLastPumpRequest) {
    const bool next = request == cloudLastPumpRequest + 1;
    cloudLastPumpRequest = request;
    const bool fresh = settingsAt > 0 && epoch - settingsAt >= -5 && epoch - settingsAt < 20;
    if (next && fresh && (manualPumpLastMs == 0 || nowMs - manualPumpLastMs >= MANUAL_PUMP_COOLDOWN)) {
      startPump(MANUAL_PUMP_MS, true);
    } else {
      enqueueEvent("pump_cooldown_blocked", "Stale/replayed request or manual watering cooldown");
    }
  }
  cloudLastAcceptedMs = nowMs;
  // Existing automation and final relay guards apply settings immediately.
  runAutomation();
#if PLANTCARE_LOCAL_GATEWAY_ENABLED
  Serial.println("[CLOUD] Heartbeat/settings confirmed (local gateway verifies cloud TLS)");
#else
  Serial.println("[CLOUD] Heartbeat/settings confirmed (direct TLS verified)");
#endif
}

static void cloudFinish(CloudJob* job) {
  if (job->status == 200) {
    if (job->kind == CloudKind::Heartbeat) cloudApplySettings(job->response, job->serverEpoch);
    else if (job->kind == CloudKind::Readings && rqHead == job->head && rqCount >= job->batch) {
      rqHead = (rqHead + job->batch) % READING_QUEUE_CAP;
      rqCount -= job->batch;
      Serial.printf("[CLOUD] Readings accepted: %d\n", job->batch);
    } else if (job->kind == CloudKind::Events && eqHead == job->head && eqCount >= job->batch) {
      eqHead = (eqHead + job->batch) % EVENT_QUEUE_CAP;
      eqCount -= job->batch;
      Serial.printf("[CLOUD] Events accepted: %d\n", job->batch);
    }
  } else {
    // Status only: response bodies and credentials never enter serial output.
    Serial.printf("[CLOUD] RPC unavailable (%d); local automation continues\n", job->status);
    cloudRetryAt = millis() + 5000;
  }
  delete job;
  cloudPending = false;
}

void serviceSupabaseCloud() {
  static uint8_t previousOutputs = 255;
  const uint8_t outputs = (act.pumpOn ? 1 : 0) | (act.ledOn ? 2 : 0) |
    (act.fanOn ? 4 : 0) | (act.heaterOn ? 8 : 0);
  if (outputs != previousOutputs) {
    Serial.printf("[CLOUD] Output mask=%u at monotonic_ms=%lu\n", outputs, millis());
    previousOutputs = outputs;
  }
  if (!cloudRequests) {
    if (cloudRetryAt && int32_t(millis() - cloudRetryAt) < 0) return;
    cloudRequests = xQueueCreate(1, sizeof(CloudJob*));
    cloudResponses = xQueueCreate(1, sizeof(CloudJob*));
    if (!cloudRequests || !cloudResponses ||
        xTaskCreatePinnedToCore(cloudWorker, "plantcare-https", 12288, nullptr, tskIDLE_PRIORITY, nullptr, 0) != pdPASS) {
      Serial.println("[CLOUD] Worker allocation failed; cloud disabled, local automation continues");
      if (cloudRequests) vQueueDelete(cloudRequests);
      if (cloudResponses) vQueueDelete(cloudResponses);
      cloudRequests = cloudResponses = nullptr;
      cloudRetryAt = millis() + 60000;
      return;
    }
  }
  CloudJob* completed = nullptr;
  if (xQueueReceive(cloudResponses, &completed, 0) == pdTRUE) cloudFinish(completed);
  if (cloudPending || WiFi.status() != WL_CONNECTED || time(nullptr) <= 1700000000 ||
      (cloudRetryAt && int32_t(millis() - cloudRetryAt) < 0)) return;
  cloudRetryAt = 0;
  const bool heartbeat = !cloudPumpBaseline || millis() - lastHeartbeatMs >= HEARTBEAT_PERIOD_MS;
  if (!heartbeat && rqCount == 0 && eqCount == 0) return;
  CloudJob* job = new (std::nothrow) CloudJob();
  if (!job) return;
  job->kind = heartbeat ? CloudKind::Heartbeat : (eqCount && (cloudPreferEvents || !rqCount)) ? CloudKind::Events : CloudKind::Readings;
  JsonDocument req;
  req["p_device_id"] = DEVICE_ID;
  req["p_device_secret"] = DEVICE_SECRET;
  if (heartbeat) {
    JsonObject p = req["p_payload"].to<JsonObject>();
    p["mode"] = cfg.manualMode ? "manual" : "auto";
    if (!sens.soilFault) p["moisture"] = sens.moisture;
    if (!sens.tempFault) { p["temperature"] = sens.temperature; p["air_humidity"] = sens.airHumidity; }
    if (!sens.lightFault) p["light_lux"] = sens.lightLux;
    p["water_ok"] = sens.waterOk;
    p["pump_on"] = act.pumpOn; p["led_on"] = act.ledOn;
    p["fan_on"] = act.fanOn; p["heater_on"] = act.heaterOn;
    p["sensor_fault"] = sens.anyFault; p["sensor_fault_detail"] = sens.faultDetail;
    p["daily_light_minutes"] = int(dailyLightSec / 60); p["offline_queue_count"] = rqCount + eqCount;
    lastHeartbeatMs = millis();
  } else if (job->kind == CloudKind::Readings) {
    job->batch = min(rqCount, 30); job->head = rqHead;
    JsonArray arr = req["p_readings"].to<JsonArray>();
    for (int i = 0; i < job->batch; i++) {
      const ReadingRecord& r = readingQueue[(rqHead + i) % READING_QUEUE_CAP];
      JsonObject o = arr.add<JsonObject>();
      o["recorded_at"] = formatIso8601(r.epochSec); o["moisture"] = r.moisture;
      o["temperature"] = r.temperature; o["air_humidity"] = r.airHumidity;
      o["light_lux"] = r.lightLux; o["water_ok"] = r.waterOk;
    }
    cloudPreferEvents = true;
  } else {
    job->batch = min(eqCount, 20); job->head = eqHead;
    JsonArray arr = req["p_events"].to<JsonArray>();
    for (int i = 0; i < job->batch; i++) {
      const EventRecord& e = eventQueue[(eqHead + i) % EVENT_QUEUE_CAP];
      JsonObject o = arr.add<JsonObject>();
      o["recorded_at"] = formatIso8601(e.epochSec); o["event_type"] = e.eventType;
      o["details"]["message"] = e.detail;
    }
    cloudPreferEvents = false;
  }
  serializeJson(req, job->body);
  if (xQueueSend(cloudRequests, &job, 0) == pdTRUE) cloudPending = true;
  else delete job;
}
