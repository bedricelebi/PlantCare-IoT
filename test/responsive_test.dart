import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plantcare/app.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/demo_repository.dart';
import 'package:plantcare/features/dashboard/presentation/dashboard_screen.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await loader.load();
  });
  testWidgets('Overview stays visible when animations are disabled', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const ProviderScope(child: PlantCareApp()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Soil moisture'), findsOneWidget);
    final fades = tester.widgetList<FadeTransition>(
      find.descendant(
        of: find.byType(DashboardScreen),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(
      fades.where((fade) => fade.opacity.value == 0),
      isEmpty,
      reason:
          'Dashboard content must never depend on a stopped opacity animation.',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(800, 1024),
    const Size(1366, 768),
    const Size(1280, 600),
    const Size(1440, 1000),
  ]) {
    testWidgets('five screens render without overflow at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plantControllerProvider.overrideWith(
              (ref) => PlantController(repository: DemoPlantRepository()),
            ),
          ],
          child: const PlantCareApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('A little care. A lot of growth.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final context = tester.element(find.byType(MaterialApp));
      final router = GoRouter.of(
        tester.element(find.text('A little care. A lot of growth.')),
      );
      for (final path in [
        '/analytics',
        '/automation',
        '/activity',
        '/settings',
        '/overview',
      ]) {
        router.go(path);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull, reason: '$path at $size');
      }
      expect(context.mounted, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
  testWidgets(
    'dark theme renders and manual watering awaits a simulated device response',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late PlantController controller;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plantControllerProvider.overrideWith(
              (ref) => controller = PlantController(
                repository: DemoPlantRepository(),
              ),
            ),
          ],
          child: const PlantCareApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await controller.toggleTheme();
      await tester.pump(const Duration(milliseconds: 300));
      expect(controller.themeMode, ThemeMode.dark);
      await tester.ensureVisible(find.text('Water now'));
      await tester.tap(find.text('Water now'));
      await tester.pump();
      expect(controller.device!.data['pump_on'], isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(controller.device!.data['pump_on'], isTrue);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(controller.device!.data['pump_on'], isFalse);
      expect(controller.cooldownSeconds, greaterThan(0));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
