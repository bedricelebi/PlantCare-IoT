import 'package:flutter_test/flutter_test.dart';
import 'package:plantcare/features/controls/domain/command.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/plant_repository.dart';
import 'package:plantcare/features/devices/domain/models.dart';

class TestRepository implements PlantRepository {
  Json live = {
    'id': 'test',
    'mode': 'manual',
    'last_seen': DateTime.now().toUtc().toIso8601String(),
    'current_moisture': 35.0,
    'current_temperature': 23.0,
    'water_ok': true,
    'pump_on': false,
    'led_on': false,
  };
  Json config = {
    ...DeviceSettings.defaults,
    'device_id': 'test',
    'mode': 'manual',
    'updated_at': 'v1',
  };
  List<DeviceEvent> activity = [];
  bool fail = false;
  @override
  Future<List<PlantDevice>> devices() async => [PlantDevice(Map.of(live))];
  @override
  Future<PlantDevice?> device(String id) async => PlantDevice(Map.of(live));
  @override
  Future<DeviceSettings?> settings(String id) async =>
      DeviceSettings(Map.of(config));
  @override
  Future<DeviceSettings> updateSettings(
    DeviceSettings previous,
    Json changes,
  ) async {
    if (fail) throw StateError('Conflict');
    config = {...config, ...changes, 'updated_at': 'v2'};
    return DeviceSettings(config);
  }

  @override
  Future<List<SensorReading>> readings(String id, DateTime since) async => [];
  @override
  Future<List<DeviceEvent>> events(String id) async => activity;
  @override
  Future<void> subscribe(
    String id,
    void Function() onDevice,
    void Function() onEvents,
    void Function(bool) onConnection,
  ) async {
    onConnection(true);
  }

  @override
  Future<void> unsubscribe() async {}
  @override
  Future<void> rename(String id, String name, String plantName) async {
    live = {...live, 'name': name, 'plant_name': plantName};
  }

  @override
  void dispose() {}
}

void main() {
  test('turning an output off during a fault does not renew another climate output', () async {
    final repository = TestRepository();
    repository.live.addAll({
      'led_on': true,
      'fan_on': true,
      'sensor_fault': true,
    });
    repository.config.addAll({
      'manual_led': true,
      'manual_fan': true,
      'manual_climate_updated_at': '2026-12-13T00:00:00Z',
    });
    final controller = PlantController(repository: repository);
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);
    await controller.sendCommand(Actuator.led, false);
    expect(repository.config['manual_led'], isFalse);
    expect(repository.config['manual_fan'], isTrue);
    expect(
      repository.config['manual_climate_updated_at'],
      '2026-12-13T00:00:00Z',
    );
  });
  test(
    'renaming refreshes the selected device and device selector together',
    () async {
      final controller = PlantController(repository: TestRepository());
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      await controller.rename('Studio ESP32', 'My monstera');
      expect(controller.device!.name, 'Studio ESP32');
      expect(controller.devices.single.name, 'Studio ESP32');
      expect(controller.devices.single.plantName, 'My monstera');
    },
  );
  test('reapplying manual mode clears stale outputs and renews the request timestamp', () async {
    final repo = TestRepository();
    repo.live['mode'] = 'auto';
    repo.config['manual_fan'] = true;
    repo.config['manual_climate_updated_at'] = '2020-01-01T00:00:00Z';
    final controller = PlantController(repository: repo);
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);
    await controller.saveAutomation({
      ...DeviceSettings.defaults,
      'mode': 'manual',
    }, controller.settings!);
    expect(repo.config['manual_fan'], isFalse);
    expect(repo.config['manual_heater'], isFalse);
    expect(repo.config['manual_led'], isFalse);
    expect(
      timestamp(repo.config['manual_climate_updated_at'])!.year,
      greaterThan(2020),
    );
    expect(
      controller.device!.mode,
      'auto',
    ); // Still waiting for real device confirmation.
  });
  test(
    'an unconfirmed command times out without inventing an active output',
    () async {
      final repo = TestRepository();
      final controller = PlantController(repository: repo);
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      controller.commands[Actuator.led] = HardwareCommand(
        actuator: Actuator.led,
        target: true,
        requestedAt: DateTime.now().toUtc().subtract(
          const Duration(seconds: 16),
        ),
        phase: CommandPhase.pending,
      );
      await controller.refreshLive();
      expect(controller.commands[Actuator.led]!.phase, CommandPhase.timedOut);
      expect(controller.device!.active(Actuator.led), isFalse);
    },
  );
  test(
    'accepted request stays pending until fresh telemetry confirms activation',
    () async {
      final repo = TestRepository();
      final controller = PlantController(repository: repo);
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      await controller.sendCommand(Actuator.led, true);
      expect(repo.config['manual_led'], isTrue);
      expect(controller.device!.active(Actuator.led), isFalse);
      expect(controller.commands[Actuator.led]!.phase, CommandPhase.pending);
      repo.live['led_on'] = true;
      repo.live['last_seen'] = DateTime.now()
          .toUtc()
          .add(const Duration(seconds: 1))
          .toIso8601String();
      await controller.refreshLive();
      expect(controller.commands[Actuator.led]!.phase, CommandPhase.confirmed);
      expect(controller.device!.active(Actuator.led), isTrue);
    },
  );
  test(
    'short pump pulse can be confirmed from a device event between heartbeats',
    () async {
      final repo = TestRepository();
      final controller = PlantController(repository: repo);
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      await controller.sendCommand(Actuator.pump, true);
      expect(repo.config['manual_pump_req_id'], 1);
      expect(controller.commands[Actuator.pump]!.phase, CommandPhase.pending);
      repo.activity = [
        DeviceEvent({
          'id': 1,
          'event_type': 'pump_start',
          'recorded_at': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 1))
              .toIso8601String(),
        }),
      ];
      await controller.refreshEvents();
      expect(controller.commands[Actuator.pump]!.phase, CommandPhase.confirmed);
      expect(controller.device!.active(Actuator.pump), isFalse);
    },
  );
  test('device rejection does not mark an output as active', () async {
    final repo = TestRepository();
    final controller = PlantController(repository: repo);
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);
    await controller.sendCommand(Actuator.pump, true);
    repo.activity = [
      DeviceEvent({
        'id': 2,
        'event_type': 'pump_blocked_empty',
        'recorded_at': DateTime.now()
            .toUtc()
            .add(const Duration(seconds: 1))
            .toIso8601String(),
      }),
    ];
    await controller.refreshEvents();
    expect(controller.commands[Actuator.pump]!.phase, CommandPhase.rejected);
    expect(controller.device!.active(Actuator.pump), isFalse);
  });
  test('failed compare-and-swap is reported as a rejected request', () async {
    final repo = TestRepository()..fail = true;
    final controller = PlantController(repository: repo);
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);
    await controller.sendCommand(Actuator.pump, true);
    expect(controller.commands[Actuator.pump]!.phase, CommandPhase.rejected);
    expect(repo.config['manual_pump_req_id'], 0);
  });
}
