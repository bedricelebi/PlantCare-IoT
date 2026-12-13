import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Native session persistence uses platform secure storage, scoped per project.
/// Web deliberately retains the SDK's browser session handling; it is not a vault.
class NativeSessionStorage extends LocalStorage {
  NativeSessionStorage(String host, {FlutterSecureStorage? storage})
    : _key = 'plantcare:$host:session',
      _storage = storage ?? const FlutterSecureStorage();
  final String _key;
  final FlutterSecureStorage _storage;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _key);
  @override
  Future<String?> accessToken() => _storage.read(key: _key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);
  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}

class NativePkceStorage extends GotrueAsyncStorage {
  NativePkceStorage(String host, {FlutterSecureStorage? storage})
    : _prefix = 'plantcare:$host:pkce:',
      _storage = storage ?? const FlutterSecureStorage();
  final String _prefix;
  final FlutterSecureStorage _storage;
  @override
  Future<String?> getItem({required String key}) =>
      _storage.read(key: '$_prefix$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: '$_prefix$key', value: value);
  @override
  Future<void> removeItem({required String key}) =>
      _storage.delete(key: '$_prefix$key');
}
