import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:plantcare/app.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/demo_repository.dart';
import 'package:plantcare/features/devices/domain/models.dart';

class DeferredDemoRepository extends DemoPlantRepository {
  final firstLoad = Completer<List<PlantDevice>>();
  var calls = 0;

  @override
  Future<List<PlantDevice>> devices() =>
      calls++ == 0 ? firstLoad.future : super.devices();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await loader.load();
  });

  testWidgets(
    'desktop scrollbar hover has an attached controller after route changes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ProviderScope(child: PlantCareApp()));
      await tester.pump(const Duration(milliseconds: 100));
      final router = GoRouter.of(tester.element(find.text('Soil moisture')));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1278, 400));
      for (final route in [
        '/analytics',
        '/automation',
        '/activity',
        '/settings',
        '/overview',
      ]) {
        router.go(route);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await mouse.moveTo(const Offset(1277, 420));
        await tester.pump(const Duration(milliseconds: 400));
        final controllers = tester
            .widgetList<Scrollbar>(find.byType(Scrollbar))
            .map((s) => s.controller)
            .whereType<ScrollController>();
        expect(controllers, isNotEmpty);
        expect(controllers.every((c) => c.hasClients), isTrue);
        expect(tester.takeException(), isNull, reason: route);
      }
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  for (final fails in [false, true]) {
    testWidgets(
      'initial ${fails ? 'error' : 'empty'} load has a visible state and retry restores the full demo',
      (tester) async {
        final repository = DeferredDemoRepository();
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
        expect(find.text('Preparing your green space'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        if (fails) {
          repository.firstLoad.completeError(
            StateError('Demo startup interrupted'),
          );
        } else {
          repository.firstLoad.complete([]);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.text(
            fails
                ? 'Could not load your plants'
                : 'Make room for something green',
          ),
          findsOneWidget,
        );
        if (fails) {
          expect(find.text('Demo startup interrupted'), findsOneWidget);
        }
        await tester.tap(find.text(fails ? 'Try again' : 'Refresh devices'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Soil moisture'), findsOneWidget);
        expect(find.text('Monstera deliciosa'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets(
    'nested route navigators have bounded viewports outside page scroll views',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: PlantCareApp()));
      await tester.pump(const Duration(milliseconds: 100));
      for (final navigator in find.byType(Navigator).evaluate()) {
        expect(
          find.ancestor(
            of: find.byWidget(navigator.widget),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        final box = navigator.findRenderObject() as RenderBox;
        expect(box.size.isFinite, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
