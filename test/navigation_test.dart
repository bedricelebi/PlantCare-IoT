import 'package:flutter/services.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plantcare/app.dart';
import 'package:plantcare/features/analytics/presentation/analytics_screen.dart';
import 'package:plantcare/features/dashboard/presentation/plant_scene.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/demo_repository.dart';
import 'package:plantcare/features/devices/domain/models.dart';

class CountingRepository extends DemoPlantRepository {
  int reads = 0, subscriptions = 0;
  @override
  Future<List<PlantDevice>> devices() {
    reads++;
    return super.devices();
  }

  @override
  Future<PlantDevice?> device(String id) {
    reads++;
    return super.device(id);
  }

  @override
  Future<DeviceSettings?> settings(String id) {
    reads++;
    return super.settings(id);
  }

  @override
  Future<List<SensorReading>> readings(String id, DateTime since) {
    reads++;
    return super.readings(id, since);
  }

  @override
  Future<List<DeviceEvent>> events(String id) {
    reads++;
    return super.events(id);
  }

  @override
  Future<void> subscribe(
    String id,
    void Function() onDevice,
    void Function() onEvents,
    void Function(bool) onConnection,
  ) {
    subscriptions++;
    return super.subscribe(id, onDevice, onEvents, onConnection);
  }
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await loader.load();
  });

  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets('section state and shell survive navigation at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = CountingRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plantControllerProvider.overrideWith(
              (ref) => PlantController(repository: repository),
            ),
          ],
          child: const PlantCareApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final shell = tester.state(find.byType(Scaffold).first);
      final scene = tester.state(find.byType(PlantScene));
      final reads = repository.reads;
      final subscriptions = repository.subscriptions;
      final router = GoRouter.of(tester.element(find.byType(PlantScene)));
      Future<void> go(String path) async {
        router.go(path);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: path);
      }

      // Exercise the actual sidebar/bottom navigation callback first.
      await tester.tap(find.text('Analytics').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final analyticsState = tester.state(find.byType(AnalyticsScreen));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Temperature'));
      await tester.pump();
      final scroll = tester
          .widget<Scrollbar>(find.byType(Scrollbar))
          .controller!;
      final offset = scroll.position.maxScrollExtent / 2;
      scroll.jumpTo(offset);
      await tester.pump();
      await go('/activity');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Needs attention'));
      await tester.pump();
      await go('/automation');
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Start below',
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, '28');
      await tester.pump();
      await go('/settings');
      await go('/analytics');
      expect(tester.state(find.byType(AnalyticsScreen)), same(analyticsState));
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Temperature'))
            .selected,
        isTrue,
      );
      expect(
        tester.widget<Scrollbar>(find.byType(Scrollbar)).controller!.offset,
        closeTo(offset, .1),
      );
      await go('/activity');
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'Needs attention'),
            )
            .selected,
        isTrue,
      );
      await go('/automation');
      expect(tester.widget<TextField>(field).controller!.text, '28');
      await go('/overview');
      expect(tester.state(find.byType(Scaffold).first), same(shell));
      expect(tester.state(find.byType(PlantScene)), same(scene));
      expect(
        repository.reads,
        reads,
        reason: 'Switching sections uses cached controller data.',
      );
      expect(repository.subscriptions, subscriptions);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets(
    'status clock leaves the shell and cached analytics chart intact',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: PlantCareApp()));
      await tester.pump(const Duration(milliseconds: 300));
      final router = GoRouter.of(tester.element(find.byType(PlantScene)));
      router.go('/analytics');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      final chart = tester.widget<LineChart>(find.byType(LineChart));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)),
        same(navigation),
      );
      expect(tester.widget<LineChart>(find.byType(LineChart)), same(chart));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('plant ticking pauses offscreen and resumes on return', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: PlantCareApp()));
    await tester.pump(const Duration(milliseconds: 300));
    final scene = tester.state(find.byType(PlantScene));
    final router = GoRouter.of(tester.element(find.byType(PlantScene)));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    router.go('/analytics');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      TickerMode.valuesOf(
        tester.element(find.byType(PlantScene, skipOffstage: false)),
      ).enabled,
      isFalse,
    );
    expect(tester.binding.transientCallbackCount, 0);
    router.go('/overview');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.state(find.byType(PlantScene)), same(scene));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
