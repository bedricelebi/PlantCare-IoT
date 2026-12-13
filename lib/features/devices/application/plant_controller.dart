import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../controls/domain/command.dart';
import '../data/demo_repository.dart';
import '../data/plant_repository.dart';
import '../domain/models.dart';

final preferencesProvider = Provider<SharedPreferences?>((ref) => null);
final startupErrorProvider = Provider<String?>((ref) => null);
final plantControllerProvider = ChangeNotifierProvider<PlantController>(
  (ref) => PlantController(
    preferences: ref.watch(preferencesProvider),
    startupError: ref.watch(startupErrorProvider),
  ),
);

class PlantController extends ChangeNotifier {
  PlantController({
    this.preferences,
    String? startupError,
    PlantRepository? repository,
    SupabaseClient? cloudClient,
  }) {
    themeMode = preferences?.getString('theme') == 'dark'
        ? ThemeMode.dark
        : ThemeMode.light;
    error = startupError;
    if (repository != null) {
      _repository = repository;
      demo = true;
      unawaited(load());
    } else if ((cloudClient != null ||
            (AppConfig.useCloud && AppConfig.configured)) &&
        startupError == null) {
      _client = cloudClient ?? Supabase.instance.client;
      _repository = SupabasePlantRepository(_client!);
      signedIn = _client!.auth.currentSession != null;
      _activeUserId = _client!.auth.currentUser?.id;
      _authSubscription = _client!.auth.onAuthStateChange.listen(
        (data) {
          final nextUserId = data.session?.user.id;
          final identityChanged = nextUserId != _activeUserId;
          if (identityChanged || data.session == null) {
            _clear();
            recoveringPassword = false;
          }
          _activeUserId = nextUserId;
          signedIn = data.session != null;
          if (data.event == AuthChangeEvent.passwordRecovery) {
            recoveringPassword = true;
          }
          if (signedIn && identityChanged) {
            unawaited(load());
          }
          _notify();
        },
        onError: (Object _) {
          error = 'Could not refresh your session. Check your connection or sign in again.';
          realtimeConnected = false;
          _notify();
        },
      );
      if (signedIn) unawaited(load());
    } else if (AppConfig.useDemo && startupError == null) {
      demo = true;
      _repository = DemoPlantRepository();
      unawaited(load());
    }
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      _resolveCommands();
      _notify();
    });
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (device != null) unawaited(refreshLive());
    });
    _historyTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (device != null) unawaited(refreshHistory());
    });
  }
  final SharedPreferences? preferences;
  SupabaseClient? _client;
  String? _activeUserId;
  PlantRepository? _repository;
  StreamSubscription<AuthState>? _authSubscription;
  Timer? _clock, _poll, _historyTimer;
  bool _disposed = false, _refreshing = false;
  int _generation = 0, _historyGeneration = 0;
  bool demo = false, signedIn = false, loading = false, saving = false;
  bool realtimeConnected = false,
      recoveringPassword = false,
      historyLoading = false;
  ThemeMode themeMode = ThemeMode.light;
  String? error, historyError;
  List<PlantDevice> devices = [];
  PlantDevice? device;
  DeviceSettings? settings;
  List<SensorReading> history = [];
  List<DeviceEvent> events = [];
  Duration historyRange = const Duration(hours: 24);
  DateTime? _lastPumpRequest;
  final Map<Actuator, HardwareCommand> commands = {};
  bool get ready => demo || signedIn;
  DateTime get now => DateTime.now().toUtc();
  bool get online => device?.onlineAt(now) ?? false;
  String? get email => _client?.auth.currentUser?.email;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _clear() {
    _generation++;
    _historyGeneration++;
    device = null;
    settings = null;
    devices = [];
    events = [];
    history = [];
    commands.clear();
    _lastPumpRequest = null;
    realtimeConnected = false;
    loading = false;
    _refreshing = false;
    historyLoading = false;
    error = null;
    historyError = null;
    unawaited(_repository?.unsubscribe());
  }

  Future<void> load() async {
    if (_repository == null || !ready || loading) return;
    loading = true;
    error = null;
    _notify();
    final gen = ++_generation;
    try {
      final rows = await _repository!.devices();
      if (_disposed || gen != _generation) return;
      devices = rows;
      if (rows.isNotEmpty) {
        final preferred = device?.id ?? preferences?.getString('device_id');
        final selected =
            rows.where((d) => d.id == preferred).firstOrNull ?? rows.first;
        await selectDevice(selected);
      } else {
        device = null;
        settings = null;
      }
    } catch (e) {
      if (gen == _generation) error = readableError(e);
    } finally {
      if (gen == _generation) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> selectDevice(PlantDevice selected) async {
    final gen = ++_generation;
    device = selected;
    settings = null;
    events = [];
    history = [];
    commands.clear();
    _lastPumpRequest = null;
    error = null;
    _refreshing = false;
    _notify();
    try {
      final row = await _repository!.settings(selected.id);
      if (_disposed || gen != _generation) return;
      settings = row;
      if (row == null) error = 'This device has no settings row. Ask the project administrator to complete device setup.';
      await _repository!.subscribe(
        selected.id,
        () {
          unawaited(refreshLive());
        },
        () {
          unawaited(refreshEvents());
        },
        (connected) {
          if (gen == _generation) {
            realtimeConnected = connected;
            _notify();
          }
        },
      );
      if (_disposed || gen != _generation) return;
      await Future.wait([refreshEvents(), refreshHistory()]);
      await preferences?.setString('device_id', selected.id);
    } catch (e) {
      if (gen == _generation) error = readableError(e);
    } finally {
      if (gen == _generation) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> refreshLive() async {
    if (_refreshing || device == null || _repository == null) return;
    _refreshing = true;
    final gen = _generation, id = device!.id;
    try {
      final results = await Future.wait([
        _repository!.device(id),
        _repository!.settings(id),
      ]);
      if (_disposed || gen != _generation) return;
      device = results[0] as PlantDevice?;
      settings = results[1] as DeviceSettings?;
      final refreshedDevice = device;
      if (refreshedDevice != null) {
        devices = devices
            .map(
              (known) =>
                  known.id == refreshedDevice.id ? refreshedDevice : known,
            )
            .toList();
      }
      error = device == null
          ? 'Device access changed. Refresh your device list.'
          : settings == null
          ? 'This device has no settings row. Ask the project administrator to complete device setup.'
          : null;
      _resolveCommands();
      await refreshEvents();
    } catch (e) {
      if (gen == _generation) error = readableError(e);
    } finally {
      if (gen == _generation) {
        _refreshing = false;
        _notify();
      }
    }
  }

  Future<void> refreshEvents() async {
    if (device == null) return;
    final gen = _generation;
    try {
      final rows = await _repository!.events(device!.id);
      if (_disposed || gen != _generation) return;
      events = rows;
      _resolveCommands();
      _notify();
    } catch (e) {
      if (gen == _generation) {
        error = readableError(e);
        _notify();
      }
    }
  }

  Future<void> setHistoryRange(Duration range) async {
    historyRange = range;
    history = [];
    await refreshHistory();
  }

  Future<void> refreshHistory() async {
    if (device == null) return;
    final gen = _generation, historyGen = ++_historyGeneration;
    historyError = null;
    historyLoading = true;
    _notify();
    try {
      final rows = await _repository!.readings(
        device!.id,
        now.subtract(historyRange),
      );
      if (_disposed || gen != _generation || historyGen != _historyGeneration) {
        return;
      }
      history = rows;
      _notify();
    } catch (e) {
      if (gen == _generation && historyGen == _historyGeneration) {
        historyError = readableError(e);
        _notify();
      }
    } finally {
      if (gen == _generation && historyGen == _historyGeneration) {
        historyLoading = false;
        _notify();
      }
    }
  }

  DateTime? get lastWatered {
    final times = events
        .where((e) => e.type == 'pump_start' || e.type == 'pump_stop')
        .map((e) => e.at)
        .toList();
    if (_lastPumpRequest != null) times.add(_lastPumpRequest!);
    times.sort();
    return times.lastOrNull;
  }

  int get cooldownSeconds {
    final last = lastWatered;
    return last == null
        ? 0
        : (60 - now.difference(last).inSeconds).clamp(0, 60);
  }

  String? blocked(Actuator actuator, bool target) {
    if (!demo &&
        (!signedIn || _client?.auth.currentSession?.isExpired != false)) {
      return 'Sign in again before sending a hardware command.';
    }
    if (device == null || settings == null) {
      return 'Device settings are unavailable.';
    }
    if (saving) return 'A settings update is in progress.';
    return HardwareSafety.blocked(
      device: device!,
      settings: settings!,
      actuator: actuator,
      target: target,
      now: now,
      lastWatered: lastWatered,
      pending: commands.values.any((c) => c.inFlight),
    );
  }

  Future<void> sendCommand(Actuator actuator, bool target) async {
    final reason = blocked(actuator, target);
    if (reason != null) throw StateError(reason);
    final gen = _generation;
    final command = HardwareCommand(
      actuator: actuator,
      target: target,
      requestedAt: now,
    );
    commands[actuator] = command;
    _notify();
    try {
      // Re-read before the CAS write; do not rely on a potentially stale slider form.
      final fresh = await _repository!.settings(device!.id);
      final freshDevice = await _repository!.device(device!.id);
      if (gen != _generation || _disposed) return;
      if (fresh == null || freshDevice == null) {
        throw StateError('Device settings are unavailable.');
      }
      final safety = HardwareSafety.blocked(
        device: freshDevice,
        settings: fresh,
        actuator: actuator,
        target: target,
        now: now,
        lastWatered: lastWatered,
      );
      if (safety != null) throw StateError(safety);
      final changes = <String, dynamic>{};
      if (actuator == Actuator.pump) {
        changes['manual_pump_req_id'] = fresh.pumpRequest + 1;
      } else {
        changes[actuator.setting] = target;
        // OFF must not renew another output's manual climate window.
        if (target) {
          changes['manual_climate_updated_at'] = now.toIso8601String();
        }
        if (actuator == Actuator.fan || actuator == Actuator.heater) {
          changes[actuator == Actuator.fan ? 'manual_heater' : 'manual_fan'] =
              false;
        }
      }
      final saved = await _repository!.updateSettings(fresh, changes);
      if (gen != _generation || _disposed) return;
      settings = saved;
      if (actuator == Actuator.pump) _lastPumpRequest = now;
      commands[actuator] = command.withPhase(CommandPhase.pending);
      _resolveCommands();
    } catch (e) {
      if (gen == _generation) {
        // Network failures may occur after a committed write: do not claim rejection.
        final uncertain = e is! StateError && e is! PostgrestException;
        commands[actuator] = command.withPhase(
          uncertain ? CommandPhase.timedOut : CommandPhase.rejected,
          uncertain
              ? 'Connection interrupted · outcome unknown; check activity before retrying.'
              : readableError(e),
        );
        if (uncertain && actuator == Actuator.pump) _lastPumpRequest = now;
      }
    }
    _notify();
  }

  void _resolveCommands() {
    for (final entry in commands.entries.toList()) {
      final command = entry.value;
      if (!command.inFlight || device == null) continue;
      final newer = events.where((e) => !e.at.isBefore(command.requestedAt));
      final key = entry.key == Actuator.led ? 'led' : entry.key.name;
      final rejects = newer.where(
        (e) => switch (entry.key) {
          Actuator.pump => [
            'pump_blocked_empty',
            'pump_cooldown_blocked',
          ].contains(e.type),
          Actuator.heater => e.type == 'heater_cutoff',
          Actuator.led => e.type == 'led_daily_limit',
          Actuator.fan => false,
        },
      );
      if (rejects.isNotEmpty) {
        commands[entry.key] = command.withPhase(
          CommandPhase.rejected,
          rejects.first.title,
        );
        continue;
      }
      final expectedEvent = entry.key == Actuator.pump
          ? 'pump_start'
          : '${key}_${command.target ? 'on' : 'off'}';
      final seenAfter = device!.lastSeen?.isAfter(command.requestedAt) ?? false;
      if (newer.any((e) => e.type == expectedEvent) ||
          (seenAfter && device!.active(entry.key) == command.target)) {
        commands[entry.key] = command.withPhase(CommandPhase.confirmed);
      } else if (now.difference(command.requestedAt) >=
          const Duration(seconds: 15)) {
        commands[entry.key] = command.withPhase(CommandPhase.timedOut);
      }
    }
  }

  Future<void> saveAutomation(Json values, DeviceSettings baseline) async {
    final errors = DeviceSettings.validate(values);
    if (errors.isNotEmpty) throw StateError(errors.join('\n'));
    if (saving || commands.values.any((c) => c.inFlight)) {
      throw StateError('Wait for the current update to finish.');
    }
    saving = true;
    _notify();
    final gen = _generation;
    try {
      final patch = {
        for (final key in DeviceSettings.automationKeys) key: values[key],
      };
      if (values['mode'] != baseline.mode ||
          (values['mode'] == 'manual' && device?.mode != 'manual')) {
        patch.addAll({
          'manual_led': false,
          'manual_fan': false,
          'manual_heater': false,
          'manual_climate_updated_at': now.toIso8601String(),
        });
      }
      final row = await _repository!.updateSettings(baseline, patch);
      if (gen == _generation) settings = row;
    } finally {
      saving = false;
      _notify();
    }
  }

  Future<void> rename(String name, String plantName) async {
    if (name.trim().isEmpty ||
        plantName.trim().isEmpty ||
        name.length > 80 ||
        plantName.length > 80) {
      throw StateError('Names must contain between 1 and 80 characters.');
    }
    await _repository!.rename(device!.id, name.trim(), plantName.trim());
    await refreshLive();
  }

  Future<void> authenticate(
    String email,
    String password, {
    bool signUp = false,
  }) async {
    if (_client == null) throw StateError('Configure Supabase first.');
    if (signUp) {
      await _client!.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: AppConfig.redirectFor(Uri.base, web: kIsWeb),
      );
    } else {
      await _client!.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    }
  }

  Future<void> resetPassword(String email) async {
    if (_client == null) throw StateError('Configure Supabase first.');
    await _client!.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: AppConfig.redirectFor(Uri.base, web: kIsWeb),
    );
  }

  Future<void> updatePassword(String password) async {
    await _client!.auth.updateUser(UserAttributes(password: password));
    recoveringPassword = false;
    _notify();
  }

  Future<void> signOut() async {
    await _client?.auth.signOut();
    _clear();
    _notify();
  }

  Future<void> toggleTheme() async {
    themeMode = themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    _notify();
    await preferences?.setString('theme', themeMode.name);
  }

  static String readableError(Object error) {
    if (error is AuthException) return error.message;
    if (error is PostgrestException) {
      return 'The database could not apply this request (${error.code ?? 'unknown'}). Check access, schema setup, and refresh.';
    }
    if (error is StateError) return error.message;
    return 'Cloud connection interrupted. Check your connection and retry.';
  }

  @override
  void dispose() {
    _disposed = true;
    _clock?.cancel();
    _poll?.cancel();
    _historyTimer?.cancel();
    unawaited(_authSubscription?.cancel());
    _repository?.dispose();
    super.dispose();
  }
}
