import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/location/location_engine.dart';
import '../core/net/api.dart';
import '../core/net/realtime.dart';
import '../core/net/session_store.dart';
import '../core/push/push.dart';
import '../core/security/app_lock.dart';
import '../data/models.dart';
import '../data/repository.dart';

// ------------------------------------------------------------------ services
// Overridden in main() once the secure session has been loaded.
final sessionStoreProvider = Provider<SessionStore>((ref) => throw UnimplementedError());
final apiProvider = Provider<Api>((ref) => throw UnimplementedError());
final repoProvider = Provider<KinshipRepository>((ref) => KinshipRepository(ref.watch(apiProvider)));
final realtimeProvider = Provider<Realtime>((ref) => Realtime(ref.watch(apiProvider)));
final locationEngineProvider = Provider<LocationEngine>((ref) => LocationEngine(ref.watch(repoProvider)));
final pushProvider = Provider<PushService>((ref) => PushService(ref.watch(repoProvider)));
final appLockProvider = Provider<AppLock>((ref) => AppLock());

// ------------------------------------------------------------------ auth
enum AuthStatus { signedOut, signedIn }

class AuthController extends Notifier<AuthStatus> {
  @override
  AuthStatus build() => ref.read(sessionStoreProvider).hasSession ? AuthStatus.signedIn : AuthStatus.signedOut;

  Future<void> completeSignIn(Json tokens) async {
    await ref.read(sessionStoreProvider).save(
          access: tokens['accessToken'] as String,
          refresh: tokens['refreshToken'] as String,
          user: tokens['userId'] as String,
        );
    state = AuthStatus.signedIn;
  }

  /// Called when the server ends the session (revoked elsewhere, password reset, theft detection).
  void sessionEnded() {
    _teardown();
    state = AuthStatus.signedOut;
  }

  Future<void> signOut() async {
    try {
      await ref.read(repoProvider).setPushToken(null);
      await ref.read(repoProvider).logout();
    } catch (_) {}
    await ref.read(sessionStoreProvider).clear();
    _teardown();
    state = AuthStatus.signedOut;
  }

  void _teardown() {
    ref.read(realtimeProvider).disconnect();
    unawaited(ref.read(locationEngineProvider).stop());
    ref.invalidate(meProvider);
    ref.invalidate(circlesProvider);
    ref.read(selectedCircleProvider.notifier).select(null);
  }
}

final authProvider = NotifierProvider<AuthController, AuthStatus>(AuthController.new);

/// Describes this device to the server so the user can recognise it in
/// Settings > Devices. Set once at startup from device_info_plus.
class DeviceIdentity {
  static String platform = 'unknown';
  static String name = '';
}

Future<Json> deviceDescriptor(WidgetRef ref) async {
  final id = await ref.read(sessionStoreProvider).deviceId();
  return {'id': id, 'name': DeviceIdentity.name, 'platform': DeviceIdentity.platform};
}

// ------------------------------------------------------------------ me
final meProvider = FutureProvider<Me>((ref) async {
  ref.watch(authProvider);
  return ref.watch(repoProvider).me();
});

// ------------------------------------------------------------------ circles
final circlesProvider = FutureProvider<List<CircleSummary>>((ref) async {
  if (ref.watch(authProvider) != AuthStatus.signedIn) return const [];
  final rt = ref.watch(realtimeProvider);
  final sub = rt.events.where((e) => e.name == 'circle_updated' || e.name == 'circle_removed').listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return ref.watch(repoProvider).circles();
});

class SelectedCircle extends Notifier<String?> {
  @override
  String? build() => null;
  void select(String? id) => state = id;
}

final selectedCircleProvider = NotifierProvider<SelectedCircle, String?>(SelectedCircle.new);

/// The circle shown on the map: the selected one, or the first.
final activeCircleIdProvider = Provider<String?>((ref) {
  final circles = ref.watch(circlesProvider).value ?? const [];
  final selected = ref.watch(selectedCircleProvider);
  if (selected != null && circles.any((c) => c.id == selected)) return selected;
  return circles.isEmpty ? null : circles.first.id;
});

/// A circle with its members, kept current by live socket updates.
class CircleDetailController extends AsyncNotifier<CircleDetail> {
  CircleDetailController(this.circleId);
  final String circleId;

  @override
  Future<CircleDetail> build() async {
    final rt = ref.watch(realtimeProvider);
    final subs = [
      rt.on('member').where((e) => e.data['circleId'] == circleId).listen((e) {
        final current = state.value;
        if (current != null) state = AsyncData(current.withMember(Member.fromJson(e.data['member'] as Json)));
      }),
      rt.on('circle_updated').where((e) => e.data['circleId'] == circleId).listen((_) => ref.invalidateSelf()),
      rt.on('connected').listen((_) => ref.invalidateSelf()),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });
    return ref.watch(repoProvider).circle(circleId);
  }
}

final circleDetailProvider = AsyncNotifierProvider.family<CircleDetailController, CircleDetail, String>(CircleDetailController.new);

final placesProvider = FutureProvider.family<List<Place>, String>((ref, circleId) async {
  final rt = ref.watch(realtimeProvider);
  final sub = rt.events
      .where((e) => (e.name == 'places_updated' && e.data['circleId'] == circleId) || (e.name == 'notification' && '${e.data['kind']}'.startsWith('place_')))
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return ref.watch(repoProvider).places(circleId);
});

final historyProvider = FutureProvider.family<History, ({String circleId, String userId, DateTime day})>((ref, args) {
  final start = DateTime(args.day.year, args.day.month, args.day.day);
  final end = start.add(const Duration(days: 1));
  final now = DateTime.now();
  return ref.watch(repoProvider).history(args.circleId, args.userId, start, end.isAfter(now) ? now : end);
});

// ------------------------------------------------------------------ chat
final threadsProvider = FutureProvider.family<List<ChatThread>, String>((ref, circleId) async {
  final rt = ref.watch(realtimeProvider);
  final sub = rt.events.where((e) => (e.name == 'message' && e.data['circleId'] == circleId) || e.name == 'read').listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return ref.watch(repoProvider).threads(circleId);
});

final unreadCountProvider = Provider.family<int, String>((ref, circleId) {
  final threads = ref.watch(threadsProvider(circleId)).value ?? const [];
  return threads.fold(0, (sum, t) => sum + t.unread);
});

/// Messages for one thread (newest last), with optimistic sending and retry.
class ChatController extends AsyncNotifier<List<ChatMessage>> {
  ChatController(this.threadId);
  final String threadId;
  bool _hasMore = true;

  @override
  Future<List<ChatMessage>> build() async {
    final rt = ref.watch(realtimeProvider);
    final sub = rt.on('message').where((e) => e.data['threadId'] == threadId).listen((e) {
      final m = ChatMessage.fromJson(e.data['message'] as Json);
      final list = [...?state.value];
      final i = list.indexWhere((x) => x.id == m.id || (x.clientId == m.clientId && x.senderId == m.senderId));
      if (i >= 0) {
        list[i] = m;
      } else {
        list.add(m);
      }
      state = AsyncData(list);
      unawaited(ref.read(repoProvider).markRead(threadId).catchError((_) {}));
    });
    ref.onDispose(sub.cancel);
    final msgs = await ref.watch(repoProvider).messages(threadId);
    _hasMore = msgs.length >= 50;
    unawaited(ref.read(repoProvider).markRead(threadId).catchError((_) {}));
    return msgs.reversed.toList();
  }

  Future<void> loadOlder() async {
    final list = state.value;
    if (!_hasMore || list == null || list.isEmpty) return;
    final older = await ref.read(repoProvider).messages(threadId, before: list.first.createdAt);
    _hasMore = older.length >= 50;
    state = AsyncData([...older.reversed, ...list]);
  }

  Future<void> send(String body, String myId) async {
    final msg = ChatMessage(id: 'local-${const Uuid().v4()}', senderId: myId, clientId: const Uuid().v4(), body: body, createdAt: DateTime.now(), state: SendState.sending);
    state = AsyncData([...?state.value, msg]);
    await _deliver(msg);
  }

  Future<void> retry(ChatMessage msg) async {
    _replace(msg.clientId, msg.copyWith(state: SendState.sending));
    await _deliver(msg);
  }

  Future<void> _deliver(ChatMessage msg) async {
    try {
      final res = await ref.read(repoProvider).sendMessage(threadId, msg.clientId, msg.body);
      _replace(msg.clientId, msg.copyWith(id: res['id'] as String, state: SendState.sent, createdAt: DateTime.parse(res['createdAt'] as String).toLocal()));
    } catch (_) {
      _replace(msg.clientId, msg.copyWith(state: SendState.failed));
    }
  }

  void _replace(String clientId, ChatMessage m) {
    state = AsyncData([for (final x in state.value ?? const <ChatMessage>[]) x.clientId == clientId ? m : x]);
  }
}

final chatProvider = AsyncNotifierProvider.family<ChatController, List<ChatMessage>, String>(ChatController.new);

// ------------------------------------------------------------------ safety
final activeSosProvider = FutureProvider<List<SosAlert>>((ref) async {
  if (ref.watch(authProvider) != AuthStatus.signedIn) return const [];
  final rt = ref.watch(realtimeProvider);
  final sub = rt.on('notification').where((e) => '${e.data['kind']}'.startsWith('sos')).listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return ref.watch(repoProvider).activeSos();
});

final emergencyContactsProvider = FutureProvider<List<EmergencyContact>>((ref) => ref.watch(repoProvider).emergencyContacts());

final notificationsProvider = FutureProvider<List<AppNotification>>((ref) async {
  final rt = ref.watch(realtimeProvider);
  final sub = rt.on('notification').listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return ref.watch(repoProvider).notifications();
});

final sessionsProvider = FutureProvider<List<DeviceSession>>((ref) => ref.watch(repoProvider).sessions());
