import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});
  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  bool _warnings = false;
  @override
  Widget build(BuildContext context) {
    final c = ref.watch(plantControllerProvider);
    final events = c.events.where((e) => !_warnings || e.warning).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          title: 'Life around your plant.',
          subtitle: 'Device-reported activity, safety events, and connection updates.',
          trailing: OutlinedButton.icon(
            onPressed: c.refreshEvents,
            icon: const Icon(LucideIcons.refreshCw, size: 15),
            label: const Text('Refresh'),
          ),
        ),
        if (c.demo)
          const Notice(
            'Demo workspace · this activity comes from the simulated device.',
          ),
        Wrap(
          spacing: 10,
          children: [
            ChoiceChip(
              label: const Text('All activity'),
              selected: !_warnings,
              onSelected: (_) => setState(() => _warnings = false),
            ),
            ChoiceChip(
              label: const Text('Needs attention'),
              selected: _warnings,
              onSelected: (_) => setState(() => _warnings = true),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (events.isEmpty)
          const Surface(
            child: EmptyState(
              title: 'A quiet moment',
              message: 'No device events in this view.',
              icon: LucideIcons.history,
            ),
          )
        else
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            child: Column(
              children: events
                  .map(
                    (event) => Column(
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  (event.warning
                                          ? Palette.amber
                                          : Palette.green)
                                      .withValues(alpha: .1),
                            ),
                            child: Icon(
                              event.warning
                                  ? LucideIcons.alertTriangle
                                  : LucideIcons.check,
                              size: 16,
                              color: event.warning
                                  ? Palette.amber
                                  : Palette.green,
                            ),
                          ),
                          title: Text(
                            event.title,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              '${dateLabel(event.at)} · ${event.type}',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Palette.muted,
                              ),
                            ),
                          ),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 15,
                            color: Palette.muted,
                          ),
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: Text(event.title),
                              content: SingleChildScrollView(
                                child: SelectableText(
                                  '${dateLabel(event.at)} Istanbul (UTC+3)\n\n${event.type}\n\n${const JsonEncoder.withIndent('  ').convert(event.data['details'] ?? {})}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (event != events.last) const Divider(height: 1),
                      ],
                    ),
                  )
                  .toList(),
            ),
          ),
        const SizedBox(height: 20),
        const Text(
          'Showing the latest 200 events. All times are Istanbul (UTC+3). Command outcomes are inferred from subsequent telemetry and event timestamps; the firmware does not return a per-command acknowledgement ID.',
          style: TextStyle(fontSize: 11, height: 1.8, color: Palette.muted),
        ),
      ],
    );
  }
}
