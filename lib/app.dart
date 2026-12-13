import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'core/theme.dart';
import 'core/widgets.dart';
import 'core/section_navigator.dart';
import 'features/auth/presentation/auth_screen.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/analytics/presentation/analytics_screen.dart';
import 'features/automation/presentation/automation_screen.dart';
import 'features/activity/presentation/activity_screen.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'features/devices/application/plant_controller.dart';

final _routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/overview',
    routes: [
      StatefulShellRoute(
        builder: (context, state, shell) => _AppShell(navigationShell: shell),
        navigatorContainerBuilder: (context, shell, children) =>
            SectionNavigator(
              currentIndex: shell.currentIndex,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/overview',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: _WorkspacePage(
                    path: state.uri.path,
                    child: const DashboardScreen(),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/analytics',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: _WorkspacePage(
                    path: state.uri.path,
                    child: const AnalyticsScreen(),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/automation',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: _WorkspacePage(
                    path: state.uri.path,
                    child: const AutomationScreen(),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/activity',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: _WorkspacePage(
                    path: state.uri.path,
                    child: const ActivityScreen(),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: _WorkspacePage(
                    path: state.uri.path,
                    requiresDevice: false,
                    child: const SettingsScreen(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: EmptyState(
        title: 'A little off the path',
        message: 'This page does not exist.',
        action: FilledButton(
          onPressed: () => context.go('/overview'),
          child: const Text('Back to my plant'),
        ),
      ),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

class PlantCareApp extends ConsumerWidget {
  const PlantCareApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(plantControllerProvider.select((c) => c.themeMode));
    return MaterialApp.router(
      title: 'PlantCare',
      debugShowCheckedModeBanner: false,
      theme: Palette.theme(Brightness.light),
      darkTheme: Palette.theme(Brightness.dark),
      themeMode: mode,
      routerConfig: ref.watch(_routerProvider),
    );
  }
}

const _destinations = [
  ('/overview', 'Overview', LucideIcons.layoutDashboard),
  ('/analytics', 'Analytics', LucideIcons.lineChart),
  ('/automation', 'Automation', LucideIcons.slidersHorizontal),
  ('/activity', 'Activity', LucideIcons.history),
  ('/settings', 'Settings', LucideIcons.settings2),
];

class _AppShell extends ConsumerWidget {
  const _AppShell({required this.navigationShell});
  final StatefulNavigationShell navigationShell;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The one-second safety/status clock must not rebuild the whole shell.
    ref.watch(
      plantControllerProvider.select(
        (c) => (
          c.ready,
          c.recoveringPassword,
          c.demo,
          c.themeMode,
          c.saving,
          c.commands.values.any((command) => command.inFlight),
          c.device?.id,
          c.devices,
        ),
      ),
    );
    final controller = ref.read(plantControllerProvider);
    if (!controller.ready || controller.recoveringPassword) {
      return const AuthScreen();
    }
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final compact = MediaQuery.sizeOf(context).width < 650;
    final index = navigationShell.currentIndex;
    final path = _destinations[index].$1;
    void selectSection(int next) {
      if (next != index) navigationShell.goBranch(next);
    }

    return Scaffold(
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Semantics(
                label: 'Desktop workspace navigation',
                container: true,
                child: _Sidebar(path: path, onSelect: selectSection),
              ),
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 80,
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 20 : 36,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (!wide) ...[
                          const Icon(
                            LucideIcons.sprout,
                            color: Palette.green,
                            size: 25,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'plantcare',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                        if (wide) ...[
                          Text(
                            'MY GREEN SPACE',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.6,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 20),
                        ],
                        if (wide && controller.device != null)
                          DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value:
                                  controller.devices.any(
                                    (d) => d.id == controller.device?.id,
                                  )
                                  ? controller.device?.id
                                  : null,
                              icon: const Padding(
                                padding: EdgeInsets.only(left: 8),
                                child: Icon(LucideIcons.chevronDown, size: 14),
                              ),
                              style: Theme.of(context).textTheme.labelLarge,
                              items: controller.devices
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d.id,
                                      child: Text(d.name),
                                    ),
                                  )
                                  .toList(),
                              onChanged:
                                  controller.saving ||
                                      controller.commands.values.any(
                                        (c) => c.inFlight,
                                      )
                                  ? null
                                  : (id) {
                                      if (id != null &&
                                          id != controller.device?.id) {
                                        controller.selectDevice(
                                          controller.devices.firstWhere(
                                            (d) => d.id == id,
                                          ),
                                        );
                                      }
                                    },
                            ),
                          ),
                        if (wide) const Spacer(),
                        if (controller.demo)
                          StatusPill(
                            compact ? 'Demo' : 'Demo workspace',
                            color: Palette.amber,
                            dot: false,
                          ),
                        const SizedBox(width: 12),
                        IconButton(
                          tooltip: 'Switch appearance',
                          onPressed: controller.toggleTheme,
                          icon: Icon(
                            controller.themeMode == ThemeMode.light
                                ? LucideIcons.moon
                                : LucideIcons.sun,
                            size: 18,
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 14),
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: Palette.sage,
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: Text(
                                'BC',
                                style: TextStyle(
                                  color: Palette.forest,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(child: navigationShell),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              animationDuration: const Duration(milliseconds: 180),
              height: 70,
              selectedIndex: index,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: selectSection,
              destinations: _destinations
                  .map(
                    (d) => NavigationDestination(
                      icon: Icon(d.$3, size: 19),
                      label: d.$2,
                    ),
                  )
                  .toList(),
            ),
    );
  }
}

class _WorkspacePage extends ConsumerStatefulWidget {
  const _WorkspacePage({
    required this.path,
    required this.child,
    this.requiresDevice = true,
  });
  final String path;
  final Widget child;
  final bool requiresDevice;

  @override
  ConsumerState<_WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends ConsumerState<_WorkspacePage> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      plantControllerProvider.select(
        (c) => (c.device?.id, c.email, c.loading, c.error, c.demo),
      ),
    );
    final controller = ref.read(plantControllerProvider);
    final compact = MediaQuery.sizeOf(context).width < 650;
    if (widget.requiresDevice && controller.device == null) {
      if (controller.loading) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(height: 20),
              Text('Preparing your green space'),
              SizedBox(height: 6),
              Text(
                'Loading your plant and its latest readings.',
                style: TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ],
          ),
        );
      }
      return SingleChildScrollView(
        child: EmptyState(
          title: controller.error != null
              ? 'Could not load your plants'
              : 'Make room for something green',
          message:
              controller.error ??
              (controller.demo
                  ? 'The demo plant is not available yet. Refresh to prepare your workspace.'
                  : 'Your account has no assigned device yet. An administrator can link your ESP32 and initialize its settings in Supabase.'),
          icon: controller.error != null
              ? LucideIcons.cloudOff
              : LucideIcons.sprout,
          action: OutlinedButton.icon(
            onPressed: controller.load,
            icon: const Icon(LucideIcons.refreshCw, size: 16),
            label: Text(
              controller.error != null ? 'Try again' : 'Refresh devices',
            ),
          ),
        ),
      );
    }
    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        primary: false,
        key: PageStorageKey('workspace:${widget.path}'),
        padding: EdgeInsets.fromLTRB(
          compact ? 18 : 36,
          compact ? 24 : 32,
          compact ? 18 : 36,
          36,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (controller.loading)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 18),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (controller.error != null)
                  Notice(
                    controller.error!,
                    warning: true,
                    onRetry: controller.refreshLive,
                  ),
                KeyedSubtree(
                  key: ValueKey((controller.email, controller.device?.id)),
                  child: widget.child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.path, required this.onSelect});
  final String path;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) => Container(
    width: 224,
    color: Palette.forest,
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 34, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        LucideIcons.sprout,
                        color: Color(0xFFD3E5BD),
                        size: 28,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'plantcare',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              letterSpacing: -.8,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 40, top: 4),
                    child: Text(
                      'GROW A LITTLE CLOSER',
                      style: TextStyle(
                        fontSize: 7,
                        letterSpacing: 1.7,
                        color: Color(0xFFADBFAC),
                      ),
                    ),
                  ),
                  const SizedBox(height: 58),
                  const Eyebrow('Your workspace', color: Color(0xFF91AC99)),
                  const SizedBox(height: 20),
                  ..._destinations.map(
                    (d) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        animationDuration: const Duration(milliseconds: 180),
                        color: path == d.$1
                            ? const Color(0xFF315340)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => onSelect(_destinations.indexOf(d)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  d.$3,
                                  size: 18,
                                  color: path == d.$1
                                      ? const Color(0xFFD5E8BA)
                                      : const Color(0xFFA1B8A8),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    d.$2,
                                    style: TextStyle(
                                      color: path == d.$1
                                          ? Colors.white
                                          : const Color(0xFFB8CCBD),
                                      fontSize: 12,
                                      fontWeight: path == d.$1
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                                AnimatedOpacity(
                                  opacity: path == d.$1 ? 1 : 0,
                                  duration: const Duration(milliseconds: 180),
                                  child: Container(
                                    width: 5,
                                    height: 5,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFCEE4AC),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF234A37),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons.leaf,
                          color: Color(0xFFB8D49E),
                          size: 22,
                        ),
                        SizedBox(height: 15),
                        Text(
                          'Small moments.\nSteady growth.',
                          style: TextStyle(
                            color: Color(0xFFE1ECD8),
                            fontSize: 15,
                            height: 1.5,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Connected care, rooted in nature.',
                          style: TextStyle(
                            color: Color(0xFF91AC99),
                            fontSize: 9,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'ISTANBUL ATLAS UNIVERSITY',
                    style: TextStyle(
                      fontSize: 7,
                      letterSpacing: 1.2,
                      color: Color(0xFF91AC99),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Team 24  /  Badri Chalabi',
                    style: TextStyle(fontSize: 9, color: Color(0xFFBDD0C1)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
