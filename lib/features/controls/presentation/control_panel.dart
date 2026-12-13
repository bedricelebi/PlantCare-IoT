import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';
import '../../devices/domain/models.dart';
import '../domain/command.dart';

IconData actuatorIcon(Actuator actuator) => switch (actuator) {
  Actuator.pump => LucideIcons.droplets,
  Actuator.led => LucideIcons.sun,
  Actuator.fan => LucideIcons.fan,
  Actuator.heater => LucideIcons.flame,
};

class ControlPanel extends ConsumerWidget {
  const ControlPanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(plantControllerProvider), device = c.device;
    if (device == null) return const SizedBox.shrink();
    final climateAt = timestamp(c.settings?.data['manual_climate_updated_at']);
    final remaining = climateAt == null
        ? 0
        : (600 - c.now.difference(climateAt).inSeconds).clamp(0, 600);
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'A little hands-on care',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              Tooltip(
                message: 'ESP32 confirms all output states and enforces the final safety limits.',
                child: Icon(
                  LucideIcons.shieldCheck,
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Four actuators. One connected environment.',
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 800
                  ? 4
                  : constraints.maxWidth >= 440
                  ? 2
                  : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: Actuator.values.map((actuator) {
                  final active = device.active(actuator),
                      command = c.commands[actuator];
                  final target = actuator == Actuator.pump ? true : !active;
                  final reason = c.blocked(actuator, target);
                  return SizedBox(
                    width: width,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                actuatorIcon(actuator),
                                size: 20,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const Spacer(),
                              StatusPill(
                                c.online
                                    ? (active ? 'Active' : 'Off')
                                    : 'Unverified',
                                color: c.online && active
                                    ? Palette.green
                                    : Palette.muted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Text(
                            actuator.label,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            switch (actuator) {
                              Actuator.pump =>
                                c.cooldownSeconds > 0
                                    ? 'Cooldown · ${c.cooldownSeconds}s remaining'
                                    : '3-second pulse · 60s cooldown',
                              Actuator.led =>
                                '${device.lightMinutes ~/ 60}h ${device.lightMinutes % 60}m used today',
                              Actuator.fan => 'Automatic release after 10 min',
                              Actuator.heater =>
                                'Safety cutoff · ${c.settings?.data['heater_cutoff_temp'] ?? 35}°C',
                            },
                            style: TextStyle(
                              fontSize: 10,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Tooltip(
                            message: reason ?? 'Send a request to the ESP32',
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: reason == null
                                    ? () async {
                                        try {
                                          await c.sendCommand(actuator, target);
                                        } catch (e) {
                                          if (context.mounted) {
                                            showMessage(
                                              context,
                                              PlantController.readableError(e),
                                            );
                                          }
                                        }
                                      }
                                    : null,
                                child: Text(
                                  command?.inFlight == true
                                      ? 'Awaiting device…'
                                      : actuator == Actuator.pump
                                      ? 'Water now'
                                      : active
                                      ? 'Turn off'
                                      : 'Turn on',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                          ),
                          if (command != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              command.label,
                              style: TextStyle(
                                fontSize: 10,
                                height: 1.5,
                                color:
                                    command.phase == CommandPhase.rejected ||
                                        command.phase == CommandPhase.timedOut
                                    ? Palette.amber
                                    : Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ],
                          if (reason != null && command?.inFlight != true) ...[
                            const SizedBox(height: 8),
                            Text(
                              reason,
                              style: TextStyle(
                                fontSize: 9,
                                height: 1.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 18),
          if (c.settings?.mode != 'manual' || device.mode != 'manual')
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                const Text(
                  'Light and climate controls require manual mode.',
                  style: TextStyle(fontSize: 10, color: Palette.muted),
                ),
                TextButton(
                  onPressed: () => context.go('/automation'),
                  child: const Text(
                    'Manage automation',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
              ],
            )
          else if (device.active(Actuator.fan) ||
              device.active(Actuator.heater))
            Text(
              'Manual climate window: ${remaining ~/ 60}m ${remaining % 60}s remaining. The ESP32 enforces expiry.',
              style: const TextStyle(fontSize: 10, color: Palette.muted),
            ),
          const Text(
            'Output badges reflect the latest device telemetry. A request alone does not activate the visual state.',
            style: TextStyle(fontSize: 10, color: Palette.muted),
          ),
        ],
      ),
    );
  }
}
