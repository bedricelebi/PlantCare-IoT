import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config.dart';
import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _name = TextEditingController(), _plant = TextEditingController();
  String? _deviceId;
  bool _saving = false;
  @override
  void dispose() {
    _name.dispose();
    _plant.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(plantControllerProvider), d = c.device;
    if (d != null && _deviceId != d.id) {
      _deviceId = d.id;
      _name.text = d.name;
      _plant.text = d.plantName;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading(
          title: 'Your space, thoughtfully set.',
          subtitle: 'Manage your plant, appearance, and cloud connection.',
        ),
        if (c.demo)
          const Notice(
            'Demo workspace · explore simulated plant care. Your changes stay in this demo.',
          ),
        if (d != null) ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Plant & device',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 22),
                if (c.devices.length > 1) ...[
                  DropdownButtonFormField<String>(
                    initialValue: d.id,
                    decoration: const InputDecoration(
                      labelText: 'Selected device',
                    ),
                    items: c.devices
                        .map(
                          (device) => DropdownMenuItem(
                            value: device.id,
                            child: Text(device.name),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      if (id != null) {
                        c.selectDevice(
                          c.devices.firstWhere((device) => device.id == id),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 18),
                ],
                TextField(
                  controller: _plant,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Plant name'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Device name'),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            setState(() => _saving = true);
                            try {
                              await c.rename(_name.text, _plant.text);
                              if (context.mounted) {
                                showMessage(
                                  context,
                                  'Your plant details have been saved.',
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showMessage(
                                  context,
                                  PlantController.readableError(e),
                                );
                              }
                            } finally {
                              if (mounted) setState(() => _saving = false);
                            }
                          },
                    child: Text(_saving ? 'Saving…' : 'Save details'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Appearance',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Dark theme', style: TextStyle(fontSize: 13)),
                subtitle: const Text(
                  'A softer view for quieter hours.',
                  style: TextStyle(fontSize: 11, color: Palette.muted),
                ),
                value: c.themeMode == ThemeMode.dark,
                onChanged: (_) => c.toggleTheme(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cloud & synchronization',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 18),
              _info(
                'Environment',
                c.demo ? 'Isolated demo device' : Uri.parse(AppConfig.url).host,
              ),
              _info(
                'Live channel',
                c.demo
                    ? 'Simulated heartbeat every 5 seconds'
                    : c.realtimeConnected
                    ? 'Realtime connected'
                    : 'Reconnecting · 5-second polling active',
              ),
              _info(
                'Last device heartbeat',
                d?.lastSeen == null
                    ? 'No heartbeat received'
                    : '${dateLabel(d!.lastSeen!)} (UTC+3)',
              ),
              _info(
                'Device offline queue',
                '${d?.queueCount ?? 0} buffered records',
              ),
              _info('Firmware clock', 'Istanbul · UTC+3'),
              const SizedBox(height: 12),
              const Text(
                'This queue belongs to the ESP32. The app does not queue hardware commands while offline. The ESP32 continues local automation during cloud outages.',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: Palette.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rooted in engineering.',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const Text(
                'PlantCare · Smart IoT Plant Care System\nIstanbul Atlas University · Team 24\nBadri Chalabi · Software Engineering',
                style: TextStyle(fontSize: 12, height: 1.9),
              ),
              const SizedBox(height: 18),
              const Text(
                'The interactive plant is an original procedural visualization. Its appearance is illustrative. Water, light, airflow, and heat effects reflect fresh device-reported output states.',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: Palette.muted,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    if (!await launchUrl(
                      Uri.parse(
                        'https://wokwi.com/projects/483279631780060161',
                      ),
                      mode: LaunchMode.externalApplication,
                    )) {
                      throw StateError('Could not open Wokwi.');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      showMessage(
                        context,
                        'Could not open Wokwi. The project link is in docs/SETUP.md.',
                      );
                    }
                  }
                },
                icon: const Icon(LucideIcons.externalLink, size: 14),
                label: const Text('Open hardware simulation'),
              ),
              TextButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'PlantCare',
                  applicationVersion: '1.0.0',
                  applicationLegalese: 'Developed by Badri Chalabi · Team 24',
                ),
                child: const Text('Open-source licenses'),
              ),
            ],
          ),
        ),
        if (!c.demo) ...[
          const SizedBox(height: 20),
          Surface(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.email ?? 'Signed in',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await c.signOut();
                    } catch (e) {
                      if (context.mounted) {
                        showMessage(context, PlantController.readableError(e));
                      }
                    }
                  },
                  icon: const Icon(LucideIcons.logOut, size: 14),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Wrap(
      spacing: 20,
      runSpacing: 4,
      children: [
        SizedBox(
          width: 170,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: Palette.muted),
          ),
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}
