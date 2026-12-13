import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:plantcare/core/auth_storage.dart';
import 'package:plantcare/core/config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Public environment configuration', () {
    test('unconfigured auto mode and explicit demo stay offline', () {
      const automatic = EnvironmentConfig();
      expect(automatic.useDemo, isTrue);
      automatic.validate();
      const demo = EnvironmentConfig(
        mode: 'demo',
        url: 'https://demo.supabase.co',
        key: 'sb_publishable_example',
      );
      expect(demo.useDemo, isTrue);
      demo.validate();
    });
    test('live mode requires full valid public configuration', () {
      expect(
        () => const EnvironmentConfig(mode: 'live').validate(),
        throwsFormatException,
      );
      expect(
        () => const EnvironmentConfig(
          mode: 'live',
          url: 'https://project.supabase.co',
        ).validate(),
        throwsFormatException,
      );
      const live = EnvironmentConfig(
        mode: 'live',
        url: 'https://project.supabase.co',
        key: 'sb_publishable_example_public_key',
      );
      expect(live.useDemo, isFalse);
      live.validate();
    });
    test('rejects secret/service-role credentials and credential-bearing URLs', () {
      for (final key in [
        'sb_secret_never_ship_this',
        '${base64Url.encode(utf8.encode('{}'))}.${base64Url.encode(utf8.encode('{"role":"service_role"}'))}.test',
      ]) {
        expect(
          () => EnvironmentConfig(
            mode: 'live',
            url: 'https://project.supabase.co',
            key: key,
          ).validate(),
          throwsFormatException,
        );
      }
      for (final url in [
        'http://project.supabase.co',
        'https://user:password@project.supabase.co',
        'https://project.supabase.co?secret=bad',
      ]) {
        expect(
          () => EnvironmentConfig(
            mode: 'live',
            url: url,
            key: 'sb_publishable_public_key',
          ).validate(),
          throwsFormatException,
        );
      }
    });
    test('redirects preserve web deployment paths and native scheme', () {
      expect(
        AppConfig.redirectFor(
          Uri.parse('https://plants.example.test/app/?code=private#/overview'),
          web: true,
        ),
        'https://plants.example.test/app/',
      );
      expect(
        AppConfig.redirectFor(
          Uri.parse('https://plants.example.test'),
          web: false,
        ),
        'io.plantcare://auth',
      );
      expect(
        () => const EnvironmentConfig(
          mode: 'live',
          url: 'https://project.supabase.co',
          key: 'sb_publishable_public_key',
          authRedirect: 'http://unsafe.example.test',
        ).validate(),
        throwsFormatException,
      );
    });
  });

  group('Native session isolation', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));
    test('sessions are project-scoped and removed on logout', () async {
      final a = NativeSessionStorage('project-a.supabase.co');
      final b = NativeSessionStorage('project-b.supabase.co');
      await a.initialize();
      await a.persistSession('TEST_ONLY_SESSION_A');
      expect(await a.hasAccessToken(), isTrue);
      expect(await a.accessToken(), 'TEST_ONLY_SESSION_A');
      expect(await b.accessToken(), isNull);
      await a.removePersistedSession();
      expect(await a.hasAccessToken(), isFalse);
    });
    test('PKCE verifiers are isolated per project and removable', () async {
      final a = NativePkceStorage('project-a.supabase.co');
      final b = NativePkceStorage('project-b.supabase.co');
      await a.setItem(key: 'verifier', value: 'TEST_ONLY_VERIFIER');
      expect(await a.getItem(key: 'verifier'), 'TEST_ONLY_VERIFIER');
      expect(await b.getItem(key: 'verifier'), isNull);
      await a.removeItem(key: 'verifier');
      expect(await a.getItem(key: 'verifier'), isNull);
    });
  });
}
