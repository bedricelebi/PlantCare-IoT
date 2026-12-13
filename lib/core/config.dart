import 'dart:convert';

abstract final class AppConfig {
  static const mode = String.fromEnvironment('APP_MODE', defaultValue: 'auto');
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const key = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  static const configured = url != '' && key != '';
  static const supplied = url != '' || key != '';
  static const authRedirect = String.fromEnvironment(
    'SUPABASE_AUTH_REDIRECT_URL',
  );
  static bool get useDemo => mode == 'demo' || (mode == 'auto' && !supplied);
  static bool get useCloud => !useDemo;
  static void validate() {
    const EnvironmentConfig(
      mode: mode,
      url: url,
      key: key,
      authRedirect: authRedirect,
    ).validate();
  }

  static String redirectFor(Uri current, {required bool web}) {
    if (!web) return 'io.plantcare://auth';
    return authRedirect.isNotEmpty
        ? authRedirect
        : Uri(
            scheme: current.scheme,
            host: current.host,
            port: current.hasPort ? current.port : null,
            path: current.path,
          ).toString();
  }
}

/// Build-time public configuration. No service keys or device secrets belong here.
class EnvironmentConfig {
  const EnvironmentConfig({
    this.mode = 'auto',
    this.url = '',
    this.key = '',
    this.authRedirect = '',
  });
  final String mode, url, key, authRedirect;
  bool get useDemo =>
      mode == 'demo' || (mode == 'auto' && url.isEmpty && key.isEmpty);

  void validate() {
    if (!['auto', 'demo', 'live'].contains(mode)) {
      throw const FormatException('APP_MODE must be auto, demo, or live.');
    }
    if (useDemo) return;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('Supabase requires an HTTPS URL.');
    }
    if (key.startsWith('sb_secret_')) {
      throw const FormatException('Secret key rejected.');
    }
    if (key.split('.').length == 3) {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(key.split('.')[1]))),
      );
      if (payload is! Map || payload['role'] != 'anon') {
        throw const FormatException('Only public anon keys are supported.');
      }
    } else if (!key.startsWith('sb_publishable_')) {
      throw const FormatException('Use a public publishable or anon key.');
    }
    if (key.trim() != key || key.contains(RegExp(r'\s'))) {
      throw const FormatException('The public key contains whitespace.');
    }
    if (authRedirect.isNotEmpty) {
      final redirect = Uri.tryParse(authRedirect);
      final loopback =
          redirect != null &&
          ['localhost', '127.0.0.1', '[::1]', '::1'].contains(redirect.host);
      if (redirect == null ||
          redirect.host.isEmpty ||
          redirect.userInfo.isNotEmpty ||
          redirect.hasQuery ||
          redirect.hasFragment ||
          !(redirect.scheme == 'https' ||
              (redirect.scheme == 'http' && loopback))) {
        throw const FormatException(
          'Auth redirect must use HTTPS or local development HTTP, without query parameters or fragments.',
        );
      }
    }
  }
}
