import 'dart:async';
import 'dart:math' as math;

import '../domain/models.dart';
import 'plant_repository.dart';

/// Isolated simulated device. Never writes demo activity to the real backend.
class DemoPlantRepository implements PlantRepository {
  static const id = 'demo-monstera';
  Json _device = {
    'id': id,
    'name': 'Living room · ESP32',
    'plant_name': 'Monstera deliciosa',
    'mode': 'auto',
    'current_moisture': 46.2,
    'current_temperature': 23.4,
    'current_air_humidity': 58.0,
    'current_light_lux': 1240.0,
    'water_ok': true,
    'pump_on': false,
    'led_on': false,
    'fan_on': false,
    'heater_on': false,
    'sensor_fault': false,
    'sensor_fault_detail': '',
    'daily_light_minutes': 267,
    'offline_queue_count': 0,
  };
  Json _settings = {
    ...DeviceSettings.defaults,
    'device_id': id,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  };
  final List<DeviceEvent> _events = [];
  final List<Timer> _timers = [];
  Timer? _heartbeat;
  Timer? _climateTimer;
  DateTime? _lastPump;
  void Function()? _onDevice, _onEvents;
  DemoPlantRepository() {
    final now = DateTime.now().toUtc();
    _device['last_seen'] = now.toIso8601String();
    for (final pair in [
      ('settings_applied', 8),
      ('pump_stop', 43),
      ('pump_start', 44),
      ('wifi_reconnected', 155),
    ]) {
      _events.add(
        DeviceEvent({
          'id': '${pair.$1}${pair.$2}',
          'device_id': id,
          'event_type': pair.$1,
          'recorded_at': now
              .subtract(Duration(minutes: pair.$2))
              .toIso8601String(),
          'details': <String, dynamic>{},
        }),
      );
    }
  }
  void _event(String type) {
    _events.insert(
      0,
      DeviceEvent({
        'id': DateTime.now().microsecondsSinceEpoch,
        'device_id': id,
        'event_type': type,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
        'details': <String, dynamic>{},
      }),
    );
    _onEvents?.call();
  }

  void _later(Duration duration, void Function() work) {
    _timers.add(Timer(duration, work));
  }

  @override
  Future<List<PlantDevice>> devices() async => [PlantDevice(Map.of(_device))];
  @override
  Future<PlantDevice?> device(String id) async => PlantDevice(Map.of(_device));
  @override
  Future<DeviceSettings?> settings(String id) async =>
      DeviceSettings(Map.of(_settings));
  @override
  Future<DeviceSettings> updateSettings(
    DeviceSettings previous,
    Json changes,
  ) async {
    if (previous.data['updated_at'] != _settings['updated_at']) {
      throw StateError('Settings changed. Refresh and retry.');
    }
    _settings = {
      ..._settings,
      ...changes,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final captured = Map<String, dynamic>.of(_settings);
    _later(const Duration(seconds: 2), () {
      _device['mode'] = captured['mode'];
      _event('settings_applied');
      for (final actuator in [Actuator.led, Actuator.fan, Actuator.heater]) {
        if (captured['mode'] == 'manual') {
          final target = captured[actuator.setting] == true;
          if (_device[actuator.telemetry] != target) {
            _device[actuator.telemetry] = target;
            _event(
              '${actuator == Actuator.led ? 'led' : actuator.name}_${target ? 'on' : 'off'}',
            );
          }
        } else {
          _device[actuator.telemetry] = false;
        }
      }
      if (changes.containsKey('manual_climate_updated_at')) {
        _climateTimer?.cancel();
        _climateTimer = Timer(const Duration(minutes: 10), () {
          _device['mode'] = 'auto';
          _device['fan_on'] = false;
          _device['heater_on'] = false;
          _settings['manual_fan'] = false;
          _settings['manual_heater'] = false;
          _event('manual_timeout_auto_revert');
          _onDevice?.call();
        });
      }
      if (changes.containsKey('manual_pump_req_id')) {
        if (_lastPump != null &&
            DateTime.now().difference(_lastPump!) <
                const Duration(seconds: 60)) {
          _event('pump_cooldown_blocked');
        } else if (_device['water_ok'] != true) {
          _event('pump_blocked_empty');
        } else {
          _lastPump = DateTime.now();
          _device['pump_on'] = true;
          _event('pump_start');
          _later(const Duration(seconds: 3), () {
            _device['pump_on'] = false;
            _device['current_moisture'] =
                (_device['current_moisture'] as num).toDouble() + 7.1;
            _event('pump_stop');
            _onDevice?.call();
          });
        }
      }
      _device['last_seen'] = DateTime.now().toUtc().toIso8601String();
      _onDevice?.call();
    });
    return DeviceSettings(Map.of(_settings));
  }

  @override
  Future<void> rename(String id, String name, String plantName) async {
    _device = {..._device, 'name': name, 'plant_name': plantName};
    _onDevice?.call();
  }

  @override
  Future<List<SensorReading>> readings(String id, DateTime since) async {
    final now = DateTime.now().toUtc();
    return List.generate(now.difference(since).inMinutes ~/ 10 + 1, (i) {
      final at = since.add(Duration(minutes: i * 10));
      final t = at.millisecondsSinceEpoch / 3600000;
      return SensorReading({
        'id': i,
        'device_id': id,
        'recorded_at': at.toIso8601String(),
        'moisture': 43 + 8 * math.sin(t / 3) + 2 * math.cos(t * 2),
        'temperature': 23 + 2 * math.sin(t / 4),
        'air_humidity': 56 + 6 * math.cos(t / 3),
        'light_lux': 1100 + 450 * math.sin(t / 3),
        'water_ok': true,
      });
    });
  }

  @override
  Future<List<DeviceEvent>> events(String id) async => List.of(_events);
  @override
  Future<void> subscribe(
    String id,
    void Function() onDevice,
    void Function() onEvents,
    void Function(bool) onConnection,
  ) async {
    await unsubscribe();
    _onDevice = onDevice;
    _onEvents = onEvents;
    onConnection(true);
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      _device['last_seen'] = DateTime.now().toUtc().toIso8601String();
      onDevice();
    });
  }

  @override
  Future<void> unsubscribe() async {
    _heartbeat?.cancel();
    _onDevice = null;
    _onEvents = null;
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _climateTimer?.cancel();
    for (final timer in _timers) {
      timer.cancel();
    }
  }
}
