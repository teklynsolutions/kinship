import 'dart:async';
import 'dart:io' show Platform;

import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';

import '../../data/models.dart';
import '../../data/repository.dart';

enum LocationPermissionState { granted, foregroundOnly, denied, deniedForever, servicesOff }

/// Collects device location in the foreground and background, buffers it
/// while offline, and uploads in small batches to save battery and data.
class LocationEngine {
  LocationEngine(this.repo);
  final KinshipRepository repo;
  final _battery = Battery();
  final List<Map<String, dynamic>> _queue = [];
  StreamSubscription<Position>? _sub;
  Timer? _heartbeat;
  DateTime _lastFlush = DateTime.fromMillisecondsSinceEpoch(0);
  Position? last;
  bool _flushing = false;

  static const _maxQueue = 500;

  Future<LocationPermissionState> permissionState() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationPermissionState.servicesOff;
    return switch (await Geolocator.checkPermission()) {
      LocationPermission.always => LocationPermissionState.granted,
      LocationPermission.whileInUse => LocationPermissionState.foregroundOnly,
      LocationPermission.deniedForever => LocationPermissionState.deniedForever,
      _ => LocationPermissionState.denied,
    };
  }

  /// iOS asks for "While Using" first; "Always" can only be requested after.
  Future<LocationPermissionState> requestPermission() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.whileInUse) p = await Geolocator.requestPermission();
    return permissionState();
  }

  LocationSettings get _settings {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        intervalDuration: const Duration(seconds: 30),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Kinship is sharing your location',
          notificationText: 'With your circles. Pause anytime in Settings.',
          enableWakeLock: false,
          setOngoing: true,
        ),
      );
    }
    return AppleSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 25,
      activityType: ActivityType.other,
      pauseLocationUpdatesAutomatically: true,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: false,
    );
  }

  Future<void> start() async {
    final state = await permissionState();
    if (state != LocationPermissionState.granted && state != LocationPermissionState.foregroundOnly) return;
    await _sub?.cancel();
    _sub = Geolocator.getPositionStream(locationSettings: _settings).listen(_onPosition, onError: (_) {});
    // Keep members' "last seen" fresh even when standing still.
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(minutes: 5), (_) => refreshNow());
    unawaited(refreshNow());
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _heartbeat?.cancel();
  }

  /// Take one fresh fix and send it immediately (pull-to-refresh, circle request, check-in).
  Future<GeoPoint?> refreshNow() async {
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 15)));
      await _onPosition(p, force: true);
      return GeoPoint(p.latitude, p.longitude, accuracy: p.accuracy, speed: p.speed, heading: p.heading);
    } catch (_) {
      final l = last;
      return l == null ? null : GeoPoint(l.latitude, l.longitude, accuracy: l.accuracy);
    }
  }

  static String _activity(double speed) {
    if (speed > 7) return 'driving';
    if (speed > 3.2) return 'cycling';
    if (speed > 2.2) return 'running';
    if (speed > 0.6) return 'walking';
    return 'still';
  }

  Future<void> _onPosition(Position p, {bool force = false}) async {
    // Drop obviously bad fixes (tower-only or stale).
    if (p.accuracy > 1500) return;
    final moved = last == null ? double.infinity : Geolocator.distanceBetween(last!.latitude, last!.longitude, p.latitude, p.longitude);
    last = p;
    int? level;
    bool? charging;
    try {
      level = await _battery.batteryLevel;
      final s = await _battery.batteryState;
      charging = s == BatteryState.charging || s == BatteryState.full;
    } catch (_) {}
    _queue.add({
      'lat': p.latitude,
      'lng': p.longitude,
      'accuracy': p.accuracy,
      'speed': p.speed >= 0 ? p.speed.clamp(0, 150) : null,
      'heading': p.heading >= 0 ? p.heading.clamp(0, 360) : null,
      'altitude': p.altitude.clamp(-500, 10000),
      'recordedAt': p.timestamp.toUtc().toIso8601String(),
      'battery': level,
      'charging': charging,
      'activity': _activity(p.speed),
    });
    if (_queue.length > _maxQueue) _queue.removeRange(0, _queue.length - _maxQueue);
    final due = DateTime.now().difference(_lastFlush) > const Duration(seconds: 20);
    if (force || due || moved > 150) await flush();
  }

  Future<void> flush() async {
    if (_flushing || _queue.isEmpty) return;
    _flushing = true;
    try {
      while (_queue.isNotEmpty) {
        final batch = _queue.take(100).toList();
        await repo.uploadLocations(batch);
        _queue.removeRange(0, batch.length);
      }
      _lastFlush = DateTime.now();
    } catch (_) {
      // Offline or server busy: keep the queue and try on the next fix.
    } finally {
      _flushing = false;
    }
  }
}
