import 'package:local_auth/local_auth.dart';

/// Optional Face ID / Touch ID / device-passcode lock when the app opens or
/// returns from the background after [graceperiod].
class AppLock {
  final _auth = LocalAuthentication();
  DateTime? _backgroundedAt;
  static const graceperiod = Duration(seconds: 30);

  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  void markBackgrounded() => _backgroundedAt = DateTime.now();

  bool shouldLockOnResume() {
    final at = _backgroundedAt;
    return at != null && DateTime.now().difference(at) > graceperiod;
  }

  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(localizedReason: 'Unlock Kinship to see your circles', biometricOnly: false);
    } catch (_) {
      return false;
    }
  }
}
