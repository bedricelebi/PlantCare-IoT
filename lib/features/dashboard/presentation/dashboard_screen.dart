import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../analytics/presentation/analytics_screen.dart';
import '../../controls/presentation/control_panel.dart';
import '../../devices/application/plant_controller.dart';
import '../../devices/domain/models.dart';
import 'plant_scene.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(plantControllerProvider), d = c.device;
    if (d == null) {
      return EmptyState(
        title: c.loading
            ? 'Preparing your green space'
            : 'Your plant is not available',
        message: c.error ?? 'Refresh your devices to load this plant.',
        action: c.loading
            ? const CircularProgressIndicator()
            : OutlinedButton(
                onPressed: c.load,
                child: const Text('Refresh devices'),
              ),
      );
    }
    final hasReadings =
        d.moisture != null && d.temperature != null && d.lux != null;
    final attention = d.sensorFault || !d.waterOk || !c.online;
    String condition() {
      if (attention) return 'Needs attention';
      if (!hasReadings) return 'Waiting for readings';
      if (c.settings == null) return 'Settings unavailable';
      if (d.moisture! < c.settings!.number('moisture_start')) {
        return 'Soil below threshold';
      }
      if (d.temperature! >= c.settings!.number('temp_cool_start')) {
        return 'Above cooling threshold';
      }
      if (d.temperature! < c.settings!.number('temp_heat_start')) {
        return 'Below heating threshold';
      }
      if (d.lux! < c.settings!.number('light_threshold')) {
        return 'Low ambient light';
      }
      return 'Within your settings';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          title: 'A little care. A lot of growth.',
          subtitle: 'Your plant’s world, beautifully connected.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.radio,
                size: 13,
                color: c.online ? Palette.green : Palette.muted,
              ),
              const SizedBox(width: 7),
              Text(
                '${c.demo ? 'Simulated sync' : 'Last sync'} · ${ageLabel(d.lastSeen)}',
                style: const TextStyle(fontSize: 10, color: Palette.muted),
              ),
            ],
          ),
        ),
        if (!c.online)
          const Notice(
            'Device offline · readings and output states below are the last reported values. Hardware commands are paused.',
            warning: true,
          ),
        if (d.sensorFault)
          Notice(
            'Sensor fault · ${d.faultDetail.isEmpty ? 'Check the sensor connection.' : d.faultDetail}',
            warning: true,
          ),
        if (!d.waterOk)
          const Notice(
            'Water reservoir empty. Refill it to safely resume watering.',
            warning: true,
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final plant = _PlantCard(
              device: d,
              demo: c.demo,
              online: c.online,
              status: condition(),
            );
            final sensors = _SensorPanel(
              device: d,
              settings: c.settings,
              online: c.online,
            );
            return constraints.maxWidth < 720
                ? Column(children: [plant, const SizedBox(height: 20), sensors])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: plant),
                      const SizedBox(width: 24),
                      Expanded(flex: 5, child: sensors),
                    ],
                  );
          },
        ),
        const SizedBox(height: 24),
        const ControlPanel(),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            final chart = Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Every drop, over time',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => context.go('/analytics'),
                        child: const Text(
                          'Explore',
                          style: TextStyle(fontSize: 10),
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Soil moisture · selected history range',
                    style: TextStyle(fontSize: 10, color: Palette.muted),
                  ),
                  const SizedBox(height: 24),
                  if (c.historyError != null)
                    Notice(c.historyError!, warning: true),
                  SizedBox(
                    height: 175,
                    child: SensorChart(
                      readings: c.history,
                      loading: c.historyLoading,
                      compact: true,
                    ),
                  ),
                ],
              ),
            );
            final activity = Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Around your plant',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'View all activity',
                        onPressed: () => context.go('/activity'),
                        icon: const Icon(LucideIcons.arrowUpRight, size: 16),
                      ),
                    ],
                  ),
                  if (c.events.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        'Device activity will appear here.',
                        style: TextStyle(color: Palette.muted),
                      ),
                    ),
                  ...c.events
                      .take(3)
                      .map(
                        (e) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              Container(
                                width: 33,
                                height: 33,
                                decoration: BoxDecoration(
                                  color:
                                      (e.warning
                                              ? Palette.amber
                                              : Palette.green)
                                          .withValues(alpha: .08),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  e.warning
                                      ? LucideIcons.alertCircle
                                      : LucideIcons.check,
                                  size: 14,
                                  color: e.warning
                                      ? Palette.amber
                                      : Palette.green,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.title,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      ageLabel(e.at),
                                      style: const TextStyle(
                                        fontSize: 9,
                                        color: Palette.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            );
            return constraints.maxWidth < 850
                ? Column(
                    children: [chart, const SizedBox(height: 24), activity],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: chart),
                      const SizedBox(width: 24),
                      Expanded(flex: 5, child: activity),
                    ],
                  );
          },
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Icon(
              c.realtimeConnected ? LucideIcons.cloud : LucideIcons.cloudOff,
              size: 13,
              color: Palette.muted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                c.demo
                    ? 'Demo workspace · all readings and device responses are simulated.'
                    : c.realtimeConnected
                    ? 'Realtime connected · five-second fallback checks enabled'
                    : 'Realtime reconnecting · checking cloud every five seconds',
                style: const TextStyle(fontSize: 9, color: Palette.muted),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PlantCard extends StatelessWidget {
  const _PlantCard({
    required this.device,
    required this.demo,
    required this.online,
    required this.status,
  });
  final PlantDevice device;
  final bool demo, online;
  final String status;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: Container(
      color: const Color(0xFFE7ECDE),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
            child: Row(
              children: [
                const Eyebrow('Your living companion', color: Palette.green),
                const Spacer(),
                StatusPill(
                  online ? 'Connected' : 'Offline',
                  color: online ? Palette.green : Palette.amber,
                ),
              ],
            ),
          ),
          SizedBox(height: 339, child: PlantScene(device: device)),
          Container(
            color: const Color(0xFFF0F2E9),
            padding: const EdgeInsets.all(23),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.plantName,
                        style: const TextStyle(
                          color: Palette.forest,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        device.name,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Palette.green,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Icon(LucideIcons.leaf, size: 18, color: Palette.green),
                    const SizedBox(height: 6),
                    Text(
                      status,
                      style: const TextStyle(fontSize: 9, color: Palette.green),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _SensorPanel extends StatelessWidget {
  const _SensorPanel({
    required this.device,
    required this.settings,
    required this.online,
  });
  final PlantDevice device;
  final DeviceSettings? settings;
  final bool online;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 18),
        child: Row(
          children: [
            Text(
              'The right conditions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            StatusPill(
              device.mode == 'auto' ? 'Automatic' : 'Manual',
              dot: false,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
      _SensorRow(
        icon: LucideIcons.droplets,
        label: 'Soil moisture',
        value: device.moisture,
        unit: '%',
        color: Palette.green,
        progress: (device.moisture ?? 0) / 100,
        note: device.moisture == null
            ? 'No reading yet'
            : device.moisture! < (settings?.number('moisture_start') ?? 30)
            ? 'Below watering threshold'
            : 'Watering starts below ${settings?.data['moisture_start'] ?? 30}%',
        online: online,
      ),
      const SizedBox(height: 12),
      _SensorRow(
        icon: LucideIcons.thermometer,
        label: 'Air temperature',
        value: device.temperature,
        unit: '°C',
        color: Palette.amber,
        progress: (device.temperature ?? 0) / 40,
        note: 'Humidity  ${device.humidity?.toStringAsFixed(0) ?? '—'}% RH',
        online: online,
      ),
      const SizedBox(height: 12),
      _SensorRow(
        icon: LucideIcons.sun,
        label: 'Light intensity',
        value: device.lux,
        unit: 'lux',
        color: Palette.blue,
        progress: (device.lux ?? 0) / 2500,
        note:
            'Grow light threshold  ${settings?.data['light_threshold'] ?? 1000} lux',
        online: online,
      ),
      const SizedBox(height: 19),
      Row(
        children: [
          Expanded(
            child: _MicroStatus(
              icon: LucideIcons.glassWater,
              title: 'Reservoir',
              value: device.waterOk ? 'Water available' : 'Refill needed',
              warning: !device.waterOk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _MicroStatus(
              icon: LucideIcons.sunrise,
              title: 'Light today',
              value:
                  '${device.lightMinutes ~/ 60}h ${device.lightMinutes % 60}m / ${settings?.data['max_light_hours'] ?? 14}h',
            ),
          ),
        ],
      ),
      const SizedBox(height: 15),
      Row(
        children: [
          Icon(
            device.queueCount == 0
                ? LucideIcons.cloud
                : LucideIcons.uploadCloud,
            size: 13,
            color: Palette.muted,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              device.queueCount == 0
                  ? 'Device queue clear · no buffered records'
                  : '${device.queueCount} device records waiting to sync',
              style: const TextStyle(fontSize: 9, color: Palette.muted),
            ),
          ),
          if (device.sensorFault)
            const Icon(
              LucideIcons.alertTriangle,
              size: 13,
              color: Palette.amber,
            ),
        ],
      ),
    ],
  );
}

class _SensorRow extends StatelessWidget {
  const _SensorRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    required this.progress,
    required this.note,
    required this.online,
  });
  final IconData icon;
  final String label, unit, note;
  final double? value;
  final Color color;
  final double progress;
  final bool online;
  @override
  Widget build(BuildContext context) => Surface(
    padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 17),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, size: 20, color: color),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    value?.toStringAsFixed(unit == 'lux' ? 0 : 1) ?? '—',
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    unit,
                    style: const TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                  if (!online) ...[
                    const SizedBox(width: 8),
                    const Text(
                      'STALE',
                      style: TextStyle(fontSize: 8, color: Palette.amber),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                note,
                style: const TextStyle(fontSize: 9, color: Palette.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 35,
          height: 35,
          child: CircularProgressIndicator(
            value: value == null ? 0 : progress.clamp(0, 1),
            strokeWidth: 3,
            backgroundColor: color.withValues(alpha: .1),
            color: color,
          ),
        ),
      ],
    ),
  );
}

class _MicroStatus extends StatelessWidget {
  const _MicroStatus({
    required this.icon,
    required this.title,
    required this.value,
    this.warning = false,
  });
  final IconData icon;
  final String title, value;
  final bool warning;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon,
        size: 16,
        color: warning ? Palette.amber : Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 9, color: Palette.muted),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 10,
                color: warning ? Palette.amber : null,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
