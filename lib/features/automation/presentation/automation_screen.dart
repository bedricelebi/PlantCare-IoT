import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';
import '../../devices/domain/models.dart';

class AutomationScreen extends ConsumerStatefulWidget {
  const AutomationScreen({super.key});
  @override
  ConsumerState<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends ConsumerState<AutomationScreen> {
  DeviceSettings? _baseline;
  final _fields = <String, TextEditingController>{};
  String _mode = 'auto';
  bool _dirty = false;
  String? _error, _success;
  void _setValues(DeviceSettings settings) {
    _baseline = settings;
    _mode = settings.mode;
    for (final key in DeviceSettings.automationKeys.where((k) => k != 'mode')) {
      (_fields[key] ??= TextEditingController()).text = '${settings.data[key]}';
    }
    _dirty = false;
    _error = null;
    _success = null;
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final controller = ref.read(plantControllerProvider);
    final values = <String, dynamic>{'mode': _mode};
    for (final entry in _fields.entries) {
      final n = num.tryParse(entry.value.text.trim());
      values[entry.key] = n;
    }
    final errors = DeviceSettings.validate(values);
    if (errors.isNotEmpty) {
      setState(() {
        _error = errors.join('\n');
        _success = null;
      });
      return;
    }
    for (final key in [
      'light_start_hour',
      'light_end_hour',
      'max_light_hours',
      'adc_dry',
      'adc_wet',
    ]) {
      values[key] = (values[key] as num).toInt();
    }
    try {
      await controller.saveAutomation(values, _baseline!);
      if (mounted) {
        setState(() {
          _setValues(controller.settings!);
          _success =
              'Settings saved${controller.demo ? ' to the demo device' : ''}. The ESP32 will apply them on its next heartbeat.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = PlantController.readableError(e);
          _success = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(plantControllerProvider);
    if (c.settings == null) {
      return const EmptyState(
        title: 'Settings are not available',
        message: 'A device_settings row must be initialized by the project administrator.',
      );
    }
    if (_baseline == null ||
        _baseline!.deviceId != c.settings!.deviceId ||
        (!_dirty &&
            _baseline!.data['updated_at'] != c.settings!.data['updated_at'])) {
      _setValues(c.settings!);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          title: 'Care, on your terms.',
          subtitle: 'Give your plant a steady routine. The ESP32 takes care of the rest.',
          trailing: FilledButton.icon(
            onPressed: c.saving || !_dirty ? null : _save,
            icon: const Icon(LucideIcons.check, size: 15),
            label: Text(c.saving ? 'Saving…' : 'Save settings'),
          ),
        ),
        if (_error != null) Notice(_error!, warning: true),
        if (_success != null) Notice(_success!),
        if (_dirty)
          const Notice(
            'You have unsaved changes. Save them before leaving this page.',
          ),
        if (!c.online)
          const Notice(
            'The device is offline. Saved settings will be applied after it reconnects.',
          ),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Operating mode',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Automatic mode follows your thresholds. Manual mode lets you request light and climate changes.',
                style: TextStyle(fontSize: 12, color: Palette.muted),
              ),
              const SizedBox(height: 20),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'auto',
                    label: Text('Automatic'),
                    icon: Icon(LucideIcons.sparkles, size: 16),
                  ),
                  ButtonSegment(
                    value: 'manual',
                    label: Text('Manual'),
                    icon: Icon(LucideIcons.hand, size: 16),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: c.saving
                    ? null
                    : (v) => setState(() {
                        _mode = v.first;
                        _dirty = true;
                        _success = null;
                      }),
              ),
              const SizedBox(height: 14),
              Text(
                'Device reports: ${c.device?.mode == 'auto' ? 'Automatic' : 'Manual'}${c.device?.mode != c.settings?.mode ? ' · mode change pending' : ''}',
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
              if (c.settings?.mode == 'manual' &&
                  c.device?.mode != 'manual' &&
                  c.online)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton(
                    onPressed: c.saving
                        ? null
                        : () {
                            setState(() {
                              _mode = 'manual';
                              _dirty = true;
                            });
                            _save();
                          },
                    child: const Text('Reapply manual mode · reset outputs'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _group(
          context,
          LucideIcons.droplets,
          'Watering',
          'A gentle pulse when the soil is dry. Start and stop values create a stable watering window.',
          [
            ('moisture_start', 'Start below', '%'),
            ('moisture_stop', 'Stop at', '%'),
            ('max_pump_sec', 'Maximum automatic pulse', 'seconds'),
          ],
        ),
        const SizedBox(height: 20),
        _group(
          context,
          LucideIcons.sun,
          'Lighting',
          'Support low natural light during the scheduled window. Hours follow the device’s Istanbul clock (UTC+3).',
          [
            ('light_threshold', 'Turn on below', 'lux'),
            ('light_start_hour', 'Schedule start hour', '0–23'),
            ('light_end_hour', 'Schedule end hour', '1–24'),
            ('max_light_hours', 'Maximum daily light', 'hours'),
          ],
        ),
        const SizedBox(height: 20),
        _group(
          context,
          LucideIcons.thermometer,
          'Climate',
          'Separate heating and cooling ranges prevent rapid switching. The heater cutoff cannot exceed 35°C.',
          [
            ('temp_cool_start', 'Start cooling above', '°C'),
            ('temp_cool_stop', 'Stop cooling at', '°C'),
            ('temp_heat_start', 'Start heating below', '°C'),
            ('temp_heat_stop', 'Stop heating at', '°C'),
            ('heater_cutoff_temp', 'Heater safety cutoff', '°C'),
          ],
        ),
        const SizedBox(height: 20),
        _group(
          context,
          LucideIcons.gauge,
          'Sensor calibration',
          'Use measured reference values for your soil sensor. Dry ADC must exceed wet ADC and both must remain inside the firmware’s fault limits.',
          [
            ('adc_dry', 'Dry reference', 'ADC'),
            ('adc_wet', 'Wet reference', 'ADC'),
          ],
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 12,
          children: [
            OutlinedButton(
              onPressed: c.saving
                  ? null
                  : () => setState(() {
                      final baseline = _baseline!;
                      _setValues(
                        DeviceSettings({
                          ...baseline.data,
                          ...DeviceSettings.defaults,
                        }),
                      );
                      _baseline = baseline;
                      _dirty = true;
                    }),
              child: const Text('Restore documented defaults'),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: !_dirty || c.saving
                      ? null
                      : () => setState(() => _setValues(c.settings!)),
                  child: const Text('Discard changes'),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: !_dirty || c.saving ? null : _save,
                  child: Text(c.saving ? 'Saving…' : 'Save settings'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Manual watering always uses a 3-second pulse and 60-second cooldown. Manual fan and heater requests expire after 10 minutes. These firmware limits cannot be changed here.',
          style: TextStyle(fontSize: 11, height: 1.8, color: Palette.muted),
        ),
      ],
    );
  }

  Widget _group(
    BuildContext context,
    IconData icon,
    String title,
    String explanation,
    List<(String, String, String)> fields,
  ) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          explanation,
          style: const TextStyle(
            fontSize: 12,
            height: 1.7,
            color: Palette.muted,
          ),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < 500
                ? constraints.maxWidth
                : (constraints.maxWidth - 20) / 2;
            return Wrap(
              spacing: 20,
              runSpacing: 20,
              children: fields
                  .map(
                    (field) => SizedBox(
                      width: width,
                      child: TextField(
                        controller: _fields[field.$1],
                        enabled: !ref.read(plantControllerProvider).saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: field.$2,
                          suffixText: field.$3,
                        ),
                        onChanged: (_) => setState(() {
                          _dirty = true;
                          _success = null;
                        }),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    ),
  );
}
