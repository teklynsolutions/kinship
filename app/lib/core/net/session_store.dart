import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

/// Tokens live in the iOS Keychain / Android Keystore-backed storage only,
/// never in plain preferences. Keychain items are device-only so they are not
/// restored onto another phone from a backup.
class SessionStore {
  SessionStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
              aOptions: AndroidOptions(),
            );

  final FlutterSecureStorage _storage;
  static const _access = 'access_token';
  static const _refresh = 'refresh_token';
  static const _device = 'device_id';
  static const _user = 'user_id';

  String? accessToken;
  String? refreshToken;
  String? userId;

  Future<void> load() async {
    accessToken = await _storage.read(key: _access);
    refreshToken = await _storage.read(key: _refresh);
    userId = await _storage.read(key: _user);
  }

  bool get hasSession => refreshToken != null;

  Future<void> save({required String access, required String refresh, required String user}) async {
    accessToken = access;
    refreshToken = refresh;
    userId = user;
    await Future.wait([
      _storage.write(key: _access, value: access),
      _storage.write(key: _refresh, value: refresh),
      _storage.write(key: _user, value: user),
    ]);
  }

  Future<void> clear() async {
    accessToken = null;
    refreshToken = null;
    userId = null;
    await Future.wait([_storage.delete(key: _access), _storage.delete(key: _refresh), _storage.delete(key: _user)]);
  }

  /// Stable per-install id, so the server can keep one session per device.
  Future<String> deviceId() async {
    final existing = await _storage.read(key: _device);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _storage.write(key: _device, value: id);
    return id;
  }
}
