import 'package:flutter_test/flutter_test.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/demo_repository.dart';
import 'package:plantcare/features/devices/domain/models.dart';

void main() {
  testWidgets(
    'demo climate expires safely and a fresh manual session can be requested',
    (tester) async {
      final controller = PlantController(repository: DemoPlantRepository());
      addTearDown(controller.dispose);
      await tester.pump();
      await controller.saveAutomation({
        ...DeviceSettings.defaults,
        'mode': 'manual',
      }, controller.settings!);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(controller.device!.mode, 'manual');
      await controller.sendCommand(Actuator.fan, true);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(controller.device!.active(Actuator.fan), isTrue);
      await tester.pump(const Duration(minutes: 10));
      await tester.pump();
      expect(controller.device!.active(Actuator.fan), isFalse);
      expect(controller.device!.active(Actuator.heater), isFalse);
      expect(controller.device!.mode, 'auto');
      expect(
        controller.events.any(
          (event) => event.type == 'manual_timeout_auto_revert',
        ),
        isTrue,
      );
      await controller.saveAutomation({
        ...DeviceSettings.defaults,
        'mode': 'manual',
      }, controller.settings!);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(controller.device!.mode, 'manual');
      expect(controller.device!.active(Actuator.fan), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
