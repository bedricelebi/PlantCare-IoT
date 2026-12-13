import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/auth_storage.dart';
import 'features/devices/application/plant_controller.dart';

Future<void> main() async {
  LucideIcons.forceCompileTimeTreeShaking();
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Manrope',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final preferences = await SharedPreferences.getInstance();
  String? startupError;
  if (AppConfig.useCloud) {
    try {
      AppConfig.validate();
      await Supabase.initialize(
        url: AppConfig.url,
        publishableKey: AppConfig.key,
        debug: false,
        authOptions: FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
          localStorage: kIsWeb
              ? null
              : NativeSessionStorage(Uri.parse(AppConfig.url).host),
          pkceAsyncStorage: kIsWeb
              ? null
              : NativePkceStorage(Uri.parse(AppConfig.url).host),
        ),
      );
    } catch (_) {
      startupError = 'Could not initialize the cloud connection. Check your configuration and restart.';
    }
  }
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        startupErrorProvider.overrideWithValue(startupError),
      ],
      child: const PlantCareApp(),
    ),
  );
}
