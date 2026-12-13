import 'package:flutter_test/flutter_test.dart';
import 'package:plantcare/features/controls/domain/command.dart';
import 'package:plantcare/features/devices/domain/models.dart';

void main() {
  final now = DateTime.utc(2026, 12, 13, 12);
  PlantDevice device([Json overrides = const {}]) => PlantDevice({
    'id': 'test',
    'last_seen': now.toIso8601String(),
    'mode': 'manual',
    'current_moisture': 35.0,
    'current_temperature': 23.0,
    'water_ok': true,
    ...overrides,
  });
  DeviceSettings settings([Json overrides = const {}]) => DeviceSettings({
    ...DeviceSettings.defaults,
    'device_id': 'test',
    'mode': 'manual',
    ...overrides,
  });
  String? blocked(
    Actuator a, {
    Json d = const {},
    Json s = const {},
    bool target = true,
    DateTime? lastWatered,
    bool pending = false,
  }) => HardwareSafety.blocked(
    device: device(d),
    settings: settings(s),
    actuator: a,
    target: target,
    now: now,
    lastWatered: lastWatered,
    pending: pending,
  );

  group('Heartbeat and sensor semantics', () {
    test('20-second threshold is strict', () {
      expect(
        device({
          'last_seen': now
              .subtract(const Duration(seconds: 19))
              .toIso8601String(),
        }).onlineAt(now),
        isTrue,
      );
      expect(
        device({
          'last_seen': now
              .subtract(const Duration(seconds: 20))
              .toIso8601String(),
        }).onlineAt(now),
        isFalse,
      );
    });
    test('missing or future heartbeat is not online', () {
      expect(device({'last_seen': null}).onlineAt(now), isFalse);
      expect(
        device({
          'last_seen': now.add(const Duration(minutes: 1)).toIso8601String(),
        }).onlineAt(now),
        isFalse,
      );
    });
    test('non-finite readings are treated as missing', () {
      expect(device({'current_moisture': double.nan}).moisture, isNull);
      expect(
        device({'current_temperature': double.infinity}).temperature,
        isNull,
      );
    });
    test('invalid percentages and negative light are treated as missing', () {
      expect(device({'current_moisture': -1}).moisture, isNull);
      expect(device({'current_air_humidity': 101}).humidity, isNull);
      expect(device({'current_light_lux': -1}).lux, isNull);
    });
  });
  group('Hardware safety', () {
    test(
      'normal manual pulse is allowed',
      () => expect(blocked(Actuator.pump), isNull),
    );
    test('offline commands and pending duplicates are blocked', () {
      for (final a in Actuator.values) {
        expect(blocked(a, d: {'last_seen': null}), isNotNull);
        expect(blocked(a, pending: true), isNotNull);
      }
    });
    test('pump requires water and a valid sensor', () {
      expect(blocked(Actuator.pump, d: {'water_ok': false}), isNotNull);
      expect(blocked(Actuator.pump, d: {'sensor_fault': true}), isNotNull);
      expect(blocked(Actuator.pump, d: {'current_moisture': null}), isNotNull);
      expect(blocked(Actuator.pump, d: {'pump_on': true}), isNotNull);
    });
    test('watering cooldown includes the full 60 seconds', () {
      expect(
        blocked(
          Actuator.pump,
          lastWatered: now.subtract(const Duration(seconds: 59)),
        ),
        isNotNull,
      );
      expect(
        blocked(
          Actuator.pump,
          lastWatered: now.subtract(const Duration(seconds: 60)),
        ),
        isNull,
      );
    });
    test('manual climate waits for telemetry mode confirmation', () {
      expect(blocked(Actuator.fan, d: {'mode': 'auto'}), isNotNull);
      expect(blocked(Actuator.led, s: {'mode': 'auto'}), isNotNull);
      expect(
        blocked(Actuator.pump, d: {'mode': 'auto'}, s: {'mode': 'auto'}),
        isNull,
      );
    });
    test(
      'fan and heater interlock checks telemetry and requested settings',
      () {
        expect(blocked(Actuator.heater, d: {'fan_on': true}), isNotNull);
        expect(blocked(Actuator.fan, d: {'heater_on': true}), isNotNull);
        expect(blocked(Actuator.heater, s: {'manual_fan': true}), isNotNull);
        expect(blocked(Actuator.fan, s: {'manual_heater': true}), isNotNull);
      },
    );
    test('heater enforces 35 degrees and a lower configured cutoff', () {
      expect(
        blocked(Actuator.heater, d: {'current_temperature': 35.0}),
        isNotNull,
      );
      expect(
        blocked(Actuator.heater, d: {'current_temperature': 34.9}),
        isNull,
      );
      expect(
        blocked(
          Actuator.heater,
          d: {'current_temperature': 30.0},
          s: {'heater_cutoff_temp': 30.0},
        ),
        isNotNull,
      );
      expect(
        blocked(Actuator.heater, d: {'current_temperature': null}),
        isNotNull,
      );
    });
    test(
      'turning off stays possible during a sensor fault',
      () => expect(
        blocked(Actuator.heater, target: false, d: {'sensor_fault': true}),
        isNull,
      ),
    );
    test(
      'daily lighting cap prevents activation',
      () => expect(
        blocked(Actuator.led, d: {'daily_light_minutes': 840}),
        isNotNull,
      ),
    );
  });
  group('Automation validation', () {
    test(
      'documented defaults are valid',
      () => expect(DeviceSettings.validate(DeviceSettings.defaults), isEmpty),
    );
    for (final invalid in <Json>[
      {'moisture_start': 40, 'moisture_stop': 30},
      {'max_pump_sec': 5.1},
      {'heater_cutoff_temp': 36},
      {'temp_heat_stop': 29},
      {'light_start_hour': 22, 'light_end_hour': 7},
      {'max_light_hours': 15},
      {'light_start_hour': 7.5},
      {'adc_dry': 1400, 'adc_wet': 3000},
      {'adc_wet': 0},
      {'moisture_start': double.nan},
      {'light_threshold': -1},
    ]) {
      test(
        'rejects $invalid',
        () => expect(
          DeviceSettings.validate({...DeviceSettings.defaults, ...invalid}),
          isNotEmpty,
        ),
      );
    }
  });
}
