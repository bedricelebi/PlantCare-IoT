typedef Json = Map<String, dynamic>;

double? reading(dynamic value) =>
    value is num && value.isFinite ? value.toDouble() : null;
DateTime? timestamp(dynamic value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

class PlantDevice {
  const PlantDevice(this.data);
  final Json data;
  // Explicit projection: never request device_secret, including in Realtime refreshes.
  static const columns =
      'id,owner_id,name,plant_name,last_seen,mode,current_moisture,current_temperature,current_air_humidity,current_light_lux,water_ok,pump_on,led_on,fan_on,heater_on,sensor_fault,sensor_fault_detail,daily_light_minutes,offline_queue_count,created_at';
  String get id => data['id'] as String;
  String get name => data['name'] as String? ?? 'Plant device';
  String get plantName => data['plant_name'] as String? ?? 'My plant';
  String get mode => data['mode'] as String? ?? 'auto';
  DateTime? get lastSeen => timestamp(data['last_seen']);
  bool onlineAt(DateTime now) {
    final age = lastSeen == null ? null : now.toUtc().difference(lastSeen!);
    return age != null &&
        age.inMilliseconds >= -5000 &&
        age < const Duration(seconds: 20);
  }

  double? get moisture => _bounded('current_moisture', 0, 100);
  double? get temperature => reading(data['current_temperature']);
  double? get humidity => _bounded('current_air_humidity', 0, 100);
  double? get lux => _bounded('current_light_lux', 0, 1000000);
  double? _bounded(String key, double min, double max) {
    final value = reading(data[key]);
    return value != null && value >= min && value <= max ? value : null;
  }

  bool get waterOk => data['water_ok'] == true;
  bool get sensorFault => data['sensor_fault'] == true;
  String get faultDetail => data['sensor_fault_detail'] as String? ?? '';
  int get lightMinutes => (data['daily_light_minutes'] as num?)?.toInt() ?? 0;
  int get queueCount => (data['offline_queue_count'] as num?)?.toInt() ?? 0;
  bool active(Actuator actuator) => data[actuator.telemetry] == true;
}

enum Actuator {
  pump('Water pump', 'pump_on', 'manual_pump_req_id'),
  led('Grow light', 'led_on', 'manual_led'),
  fan('Cooling fan', 'fan_on', 'manual_fan'),
  heater('PTC heater', 'heater_on', 'manual_heater');

  const Actuator(this.label, this.telemetry, this.setting);
  final String label, telemetry, setting;
}

class DeviceSettings {
  DeviceSettings(Json data) : data = Map.unmodifiable(data);
  final Json data;
  String get deviceId => data['device_id'] as String;
  String get mode => data['mode'] as String? ?? 'auto';
  int get pumpRequest => (data['manual_pump_req_id'] as num?)?.toInt() ?? 0;
  double number(String key) => (data[key] as num).toDouble();
  static const defaults = <String, dynamic>{
    'mode': 'auto',
    'moisture_start': 30.0,
    'moisture_stop': 40.0,
    'max_pump_sec': 5.0,
    'light_threshold': 1000.0,
    'light_start_hour': 7,
    'light_end_hour': 21,
    'max_light_hours': 14,
    'temp_cool_start': 28.0,
    'temp_cool_stop': 25.0,
    'temp_heat_start': 18.0,
    'temp_heat_stop': 21.0,
    'heater_cutoff_temp': 35.0,
    'adc_dry': 3000,
    'adc_wet': 1400,
    'manual_pump_req_id': 0,
    'manual_led': false,
    'manual_fan': false,
    'manual_heater': false,
    'manual_climate_updated_at': null,
  };
  static const automationKeys = [
    'mode',
    'moisture_start',
    'moisture_stop',
    'max_pump_sec',
    'light_threshold',
    'light_start_hour',
    'light_end_hour',
    'max_light_hours',
    'temp_cool_start',
    'temp_cool_stop',
    'temp_heat_start',
    'temp_heat_stop',
    'heater_cutoff_temp',
    'adc_dry',
    'adc_wet',
  ];
  static List<String> validate(Json values) {
    final errors = <String>[];
    double n(String key) => reading(values[key]) ?? double.nan;
    void range(String key, double min, double max, String label) {
      if (!n(key).isFinite || n(key) < min || n(key) > max) {
        errors.add('$label must be between $min and $max.');
      }
    }

    if (!['auto', 'manual'].contains(values['mode'])) {
      errors.add('Choose an operating mode.');
    }
    range('moisture_start', 5, 90, 'Watering start');
    range('moisture_stop', 10, 95, 'Watering stop');
    if (!(n('moisture_stop') > n('moisture_start'))) {
      errors.add('Watering stop must exceed watering start.');
    }
    range('max_pump_sec', 0.1, 5, 'Pump pulse');
    range('light_threshold', 0, 1000000, 'Light threshold');
    range('light_start_hour', 0, 23, 'Start hour');
    range('light_end_hour', 1, 24, 'End hour');
    range('max_light_hours', 1, 14, 'Daily lighting limit');
    for (final key in [
      'light_start_hour',
      'light_end_hour',
      'max_light_hours',
      'adc_dry',
      'adc_wet',
    ]) {
      if (!n(key).isFinite || n(key) != n(key).truncateToDouble()) {
        errors.add('$key requires a whole number.');
      }
    }
    if (!(n('light_start_hour') < n('light_end_hour'))) {
      errors.add('Lighting must end after it starts on the same day.');
    }
    if (n('max_light_hours') > n('light_end_hour') - n('light_start_hour')) {
      errors.add('Daily lighting limit must fit inside the schedule.');
    }
    for (final key in [
      'temp_cool_start',
      'temp_cool_stop',
      'temp_heat_start',
      'temp_heat_stop',
    ]) {
      range(key, -10, 60, key.replaceAll('_', ' '));
    }
    range('heater_cutoff_temp', 1, 35, 'Heater cutoff');
    if (!(n('temp_heat_start') < n('temp_heat_stop') &&
        n('temp_heat_stop') < n('temp_cool_stop') &&
        n('temp_cool_stop') < n('temp_cool_start') &&
        n('temp_cool_start') < n('heater_cutoff_temp'))) {
      errors.add(
        'Temperatures must follow: heater start < heater stop < fan stop < fan start < safety cutoff.',
      );
    }
    range('adc_dry', 200, 3900, 'Dry ADC');
    range('adc_wet', 200, 3900, 'Wet ADC');
    if (!(n('adc_dry') > n('adc_wet'))) {
      errors.add('Dry ADC must exceed wet ADC.');
    }
    return errors;
  }
}

class SensorReading {
  const SensorReading(this.data);
  final Json data;
  static const columns =
      'id,device_id,recorded_at,moisture,temperature,air_humidity,light_lux,water_ok';
  DateTime get at => timestamp(data['recorded_at'])!;
  double? value(String key) => reading(data[key]);
}

class DeviceEvent {
  const DeviceEvent(this.data);
  final Json data;
  static const columns = 'id,device_id,recorded_at,event_type,details';
  String get id => '${data['id']}';
  DateTime get at => timestamp(data['recorded_at'])!;
  String get type => data['event_type'] as String;
  String get title => eventTitles[type] ?? type.replaceAll('_', ' ');
  bool get warning => [
    'pump_timeout',
    'pump_blocked_empty',
    'pump_cooldown_blocked',
    'sensor_fault',
    'heater_cutoff',
    'led_daily_limit',
  ].contains(type);
  static const eventTitles = {
    'pump_start': 'Watering started',
    'pump_stop': 'Watering complete',
    'pump_timeout': 'Pump safety timer reached',
    'pump_blocked_empty': 'Watering blocked · reservoir empty',
    'pump_cooldown_blocked': 'Watering blocked · cooling down',
    'led_on': 'Grow light turned on',
    'led_off': 'Grow light turned off',
    'led_daily_limit': 'Daily lighting limit reached',
    'fan_on': 'Cooling fan started',
    'fan_off': 'Cooling fan stopped',
    'heater_on': 'Heater started',
    'heater_off': 'Heater stopped',
    'heater_cutoff': 'Heater safety cutoff',
    'sensor_fault': 'Sensor needs attention',
    'sensor_recovered': 'Sensor connection restored',
    'wifi_reconnected': 'Device reconnected',
    'settings_applied': 'Automation settings applied',
    'manual_timeout_auto_revert': 'Manual climate timer expired',
  };
}
