import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';
import '../../devices/domain/models.dart';

const metrics = [
  ('moisture', 'Soil moisture', '%', Palette.green),
  ('temperature', 'Temperature', '°C', Palette.amber),
  ('light_lux', 'Light intensity', 'lux', Palette.blue),
  ('air_humidity', 'Air humidity', '%', Palette.green),
];

class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});
  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  String _metric = 'moisture';
  @override
  Widget build(BuildContext context) {
    ref.watch(
      plantControllerProvider.select(
        (c) => (c.history, c.historyLoading, c.historyError, c.demo),
      ),
    );
    final c = ref.read(plantControllerProvider),
        metric = metrics.firstWhere((m) => m.$1 == _metric);
    final values = c.history
        .map((r) => r.value(_metric))
        .whereType<double>()
        .toList();
    final min = values.isEmpty ? null : values.reduce(math.min),
        max = values.isEmpty ? null : values.reduce(math.max);
    final avg = values.isEmpty
        ? null
        : values.reduce((a, b) => a + b) / values.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          title: 'Growth, in perspective.',
          subtitle: 'Explore the environment around your plant.',
          trailing: OutlinedButton.icon(
            icon: const Icon(LucideIcons.copy, size: 15),
            label: const Text('Copy CSV'),
            onPressed: c.history.isEmpty
                ? null
                : () async {
                    final csv = StringBuffer(
                      'recorded_at_utc,moisture_percent,temperature_c,air_humidity_percent,light_lux,water_ok\r\n',
                    );
                    for (final r in c.history) {
                      csv.writeln(
                        '${r.at.toIso8601String()},${r.value('moisture') ?? ''},${r.value('temperature') ?? ''},${r.value('air_humidity') ?? ''},${r.value('light_lux') ?? ''},${r.data['water_ok']}',
                      );
                    }
                    await Clipboard.setData(
                      ClipboardData(text: csv.toString()),
                    );
                    if (context.mounted) {
                      showMessage(context, 'CSV copied. Timestamps are UTC.');
                    }
                  },
          ),
        ),
        if (c.demo)
          const Notice(
            'Demo workspace · these historical readings are simulated.',
          ),
        if (c.historyError != null)
          Notice(c.historyError!, warning: true, onRetry: c.refreshHistory),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: metrics
              .map(
                (m) => ChoiceChip(
                  label: Text(m.$2),
                  selected: m.$1 == _metric,
                  onSelected: (_) => setState(() => _metric = m.$1),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < 520
                ? (constraints.maxWidth - 12) / 2
                : (constraints.maxWidth - 36) / 4;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _stat(context, width, 'Average', avg, metric.$3),
                _stat(context, width, 'Lowest', min, metric.$3),
                _stat(context, width, 'Highest', max, metric.$3),
                SizedBox(
                  width: width,
                  child: Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Eyebrow('Samples'),
                        const SizedBox(height: 16),
                        Text(
                          '${values.length}',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '10-minute intervals',
                          style: TextStyle(fontSize: 10, color: Palette.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 14,
                children: [
                  Text(
                    metric.$2,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const RangeSelector(),
                ],
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 300,
                child: SensorChart(
                  readings: c.history,
                  loading: c.historyLoading,
                  metric: _metric,
                  color: metric.$4,
                  unit: metric.$3,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Historical readings are recorded every 10 minutes. Gaps indicate missing samples; buffered readings retain their original time. Display times: Istanbul (UTC+3).',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.7,
                  color: Palette.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Notice(
          'Readings describe environmental conditions. They do not provide a scientifically validated plant health diagnosis.',
        ),
      ],
    );
  }

  Widget _stat(
    BuildContext context,
    double width,
    String label,
    double? value,
    String unit,
  ) => SizedBox(
    width: width,
    child: Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(label),
          const SizedBox(height: 16),
          Text(
            value == null
                ? '—'
                : '${value.toStringAsFixed(unit == 'lux' ? 0 : 1)} $unit',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 4),
          const Text(
            'Selected time range',
            style: TextStyle(fontSize: 10, color: Palette.muted),
          ),
        ],
      ),
    ),
  );
}

class RangeSelector extends ConsumerWidget {
  const RangeSelector({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(plantControllerProvider.select((c) => c.historyRange));
    final c = ref.read(plantControllerProvider);
    return SegmentedButton<int>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontFamily: 'Manrope', fontSize: 10),
        side: BorderSide.none,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      ),
      segments: const [
        ButtonSegment(value: 1, label: Text('1 hour')),
        ButtonSegment(value: 24, label: Text('24 hours')),
        ButtonSegment(value: 168, label: Text('7 days')),
      ],
      selected: {c.historyRange.inHours},
      onSelectionChanged: (values) =>
          c.setHistoryRange(Duration(hours: values.first)),
    );
  }
}

class SensorChart extends StatelessWidget {
  const SensorChart({
    super.key,
    required this.readings,
    this.metric = 'moisture',
    this.color = Palette.green,
    this.unit = '%',
    this.compact = false,
    this.loading = false,
  });
  final List<SensorReading> readings;
  final String metric, unit;
  final Color color;
  final bool compact;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    if (loading && readings.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (readings.where((r) => r.value(metric) != null).isEmpty) {
      return const EmptyState(
        title: 'Waiting for the first reading',
        message: 'Historical samples will appear here after the device uploads them.',
        icon: LucideIcons.lineChart,
      );
    }
    final start = readings.first.at;
    final segments = <List<FlSpot>>[];
    var segment = <FlSpot>[];
    SensorReading? previous;
    for (final r in readings) {
      if (r.value(metric) == null ||
          (previous != null &&
              r.at.difference(previous.at) > const Duration(minutes: 15))) {
        if (segment.isNotEmpty) segments.add(segment);
        segment = [];
      }
      final value = r.value(metric);
      if (value != null) {
        segment.add(FlSpot(r.at.difference(start).inSeconds / 3600, value));
      }
      previous = r;
    }
    if (segment.isNotEmpty) segments.add(segment);
    final values = segments.expand((s) => s).map((s) => s.y).toList();
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final pad = math.max((high - low) * .25, unit == 'lux' ? 100.0 : 3.0);
    final minY = metric == 'temperature' ? low - pad : math.max(0.0, low - pad);
    final maxY = high + pad;
    final maxX = math.max(
      1.0 / 6,
      readings.last.at.difference(start).inSeconds / 3600,
    );
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: (maxY - minY) / 4,
          getDrawingHorizontalLine: (_) => FlLine(
            color: Theme.of(context).colorScheme.outlineVariant,
            strokeWidth: 1,
            dashArray: [3, 5],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: unit == 'lux' ? 44 : 34,
              interval: (maxY - minY) / 4,
              getTitlesWidget: (value, meta) => Text(
                value.toStringAsFixed(0),
                style: const TextStyle(fontSize: 9, color: Palette.muted),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: maxX / (compact ? 3 : 4),
              getTitlesWidget: (value, meta) {
                if (value < 0 || value > maxX) return const SizedBox.shrink();
                final at = start.add(Duration(seconds: (value * 3600).round()));
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    maxX > 48
                        ? '${istanbulTime(at).day}/${istanbulTime(at).month}'
                        : clockLabel(at),
                    style: const TextStyle(fontSize: 9, color: Palette.muted),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => spots
                .map(
                  (spot) => LineTooltipItem(
                    '${clockLabel(start.add(Duration(seconds: (spot.x * 3600).round())))}\n${spot.y.toStringAsFixed(unit == 'lux' ? 0 : 1)} $unit',
                    const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                )
                .toList(),
            getTooltipColor: (_) => Palette.forest,
          ),
        ),
        lineBarsData: segments
            .map(
              (spots) => LineChartBarData(
                spots: spots,
                isCurved: false,
                color: color,
                barWidth: 2,
                isStrokeCapRound: true,
                dotData: FlDotData(show: spots.length == 1),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: .14),
                      color.withValues(alpha: .005),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Palette.motion,
    );
  }
}
