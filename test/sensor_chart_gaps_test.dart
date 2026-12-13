import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plantcare/features/analytics/presentation/analytics_screen.dart';
import 'package:plantcare/features/devices/domain/models.dart';

SensorReading sample(String at, double? moisture) =>
    SensorReading({'recorded_at': at, 'moisture': moisture});

Future<List<LineChartBarData>> renderChart(
  WidgetTester tester,
  List<SensorReading> readings,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(height: 400, child: SensorChart(readings: readings)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
  return tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
}

void main() {
  testWidgets('live fault trace preserves the break at NULL moisture', (
    tester,
  ) async {
    // Exact readings surrounding the observed live break, in UTC.
    final lines = await renderChart(tester, [
      sample('2026-12-13T13:24:42Z', 52.5102),
      sample('2026-12-13T13:24:58Z', 51.4873),
      sample('2026-12-13T13:32:02Z', null),
      sample('2026-12-13T13:32:19Z', 53.056),
      sample('2026-12-13T13:32:35Z', 52.0333),
    ]);
    expect(lines, hasLength(2));
    expect(lines[0].spots.map((point) => point.y), [52.5102, 51.4873]);
    expect(lines[1].spots.map((point) => point.y), [53.056, 52.0333]);
    expect(lines[0].spots.last.x, lessThan(lines[1].spots.first.x));
  });

  testWidgets('normal ten-minute readings form one continuous line', (
    tester,
  ) async {
    final lines = await renderChart(tester, [
      sample('2026-12-13T13:00:00Z', 50),
      sample('2026-12-13T13:10:00Z', 49),
      sample('2026-12-13T13:20:00Z', 48),
    ]);
    expect(lines, hasLength(1));
    expect(lines.single.spots.map((point) => point.y), [50, 49, 48]);
  });

  testWidgets(
    'the live fifteen-minute-plus interval preserves an isolated point',
    (tester) async {
      final lines = await renderChart(tester, [
        sample('2026-12-13T13:33:22Z', 48.9617),
        sample('2026-12-13T13:33:38Z', 47.9374),
        sample('2026-12-13T13:49:17Z', 35.729),
      ]);
      expect(lines, hasLength(2));
      expect(lines[0].spots.map((point) => point.y), [48.9617, 47.9374]);
      expect(lines[1].spots.map((point) => point.y), [35.729]);
      expect(lines[1].dotData.show, isTrue);
    },
  );
}
