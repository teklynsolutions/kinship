import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../data/repository.dart';

/// Push notifications through Firebase Cloud Messaging (APNs on iOS).
/// Firebase is optional during development: without its config files the app
/// still runs and relies on the live socket for in-app alerts.
class PushService {
  PushService(this.repo);
  final KinshipRepository repo;
  final _local = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<Map<String, dynamic>>.broadcast();
  void Function()? onLocationRequest;
  bool _ready = false;

  Stream<Map<String, dynamic>> get taps => _taps.stream;

  Future<void> init() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    } catch (_) {
      return; // Not configured (no GoogleService-Info.plist / google-services.json).
    }
    _ready = true;
    await _local.initialize(
      settings: const InitializationSettings(
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel('kinship_critical', 'Emergency alerts', importance: Importance.max));
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel('kinship_default', 'Circle updates', importance: Importance.defaultImportance));

    FirebaseMessaging.onMessage.listen((m) {
      if (m.data['type'] == 'location_request') return onLocationRequest?.call();
    });
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _taps.add(m.data));
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _taps.add(initial.data);
    // The API sends to FCM registration tokens; keep the token APIs until the
    // server moves to installation-ID direct send.
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((t) => repo.setPushToken(t).catchError((_) {}));
  }

  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final s = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true, criticalAlert: true);
    final ok = s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
    if (ok) await registerToken();
    return ok;
  }

  Future<void> registerToken() async {
    if (!_ready) return;
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await repo.setPushToken(token);
    } catch (_) {}
  }
}
