import '../core/net/api.dart';
import 'models.dart';

/// Typed access to every Kinship API endpoint. Screens never build URLs.
class KinshipRepository {
  KinshipRepository(this.api);
  final Api api;

  // ---------------------------------------------------------------- auth
  Future<void> register({required String email, required String password, required String firstName, required String lastName}) =>
      api.post('/v1/auth/register', {'email': email, 'password': password, 'firstName': firstName, 'lastName': lastName}, false);

  Future<Json> verifyEmail(String email, String code, Json device) =>
      api.post('/v1/auth/verify-email', {'email': email, 'code': code, 'device': device}, false);

  Future<void> resendCode(String email) => api.post('/v1/auth/resend-code', {'email': email}, false);

  Future<Json> login(String email, String password, Json device) =>
      api.post('/v1/auth/login', {'email': email, 'password': password, 'device': device}, false);

  Future<void> forgotPassword(String email) => api.post('/v1/auth/password/forgot', {'email': email}, false);

  Future<void> resetPassword(String email, String code, String password) =>
      api.post('/v1/auth/password/reset', {'email': email, 'code': code, 'password': password}, false);

  Future<void> logout() => api.post('/v1/auth/logout');

  Future<List<DeviceSession>> sessions() async =>
      ((await api.get('/v1/auth/sessions'))['sessions'] as List).map((s) => DeviceSession.fromJson(s as Json)).toList();

  Future<void> revokeSession(String id) => api.delete('/v1/auth/sessions/$id');

  Future<void> setPushToken(String? token) => api.put('/v1/auth/push-token', {'token': token});

  // ---------------------------------------------------------------- me
  Future<Me> me() async => Me.fromJson(await api.get('/v1/me'));

  Future<void> updateMe({String? firstName, String? lastName, String? avatarColor, Json? settings}) => api.patch('/v1/me', {
        'firstName': ?firstName,
        'lastName': ?lastName,
        'avatarColor': ?avatarColor,
        'settings': ?settings,
      });

  Future<void> changePassword(String current, String next) => api.post('/v1/me/password', {'currentPassword': current, 'newPassword': next});
  Future<void> startPhoneVerification(String phone) => api.post('/v1/me/phone', {'phone': phone});
  Future<void> verifyPhone(String phone, String code) => api.post('/v1/me/phone/verify', {'phone': phone, 'code': code});
  Future<void> setSosPin(String pin, String password) => api.put('/v1/me/sos-pin', {'pin': pin, 'password': password});
  Future<Json> exportData() => api.get('/v1/me/export');
  Future<void> deleteAccount(String password) => api.delete('/v1/me', {'password': password});

  Future<List<AppNotification>> notifications() async =>
      ((await api.get('/v1/notifications'))['notifications'] as List).map((n) => AppNotification.fromJson(n as Json)).toList();
  Future<void> markNotificationsRead() => api.post('/v1/notifications/read');

  Future<List<EmergencyContact>> emergencyContacts() async =>
      ((await api.get('/v1/me/emergency-contacts'))['contacts'] as List).map((c) => EmergencyContact.fromJson(c as Json)).toList();
  Future<void> addEmergencyContact(String name, {String? phone, String? email}) =>
      api.post('/v1/me/emergency-contacts', {'name': name, 'phone': ?phone, 'email': ?email});
  Future<void> removeEmergencyContact(String id) => api.delete('/v1/me/emergency-contacts/$id');

  // ---------------------------------------------------------------- circles
  Future<List<CircleSummary>> circles() async =>
      ((await api.get('/v1/circles'))['circles'] as List).map((c) => CircleSummary.fromJson(c as Json)).toList();
  Future<CircleDetail> circle(String id) async => CircleDetail.fromJson(await api.get('/v1/circles/$id'));
  Future<({String id, Invite invite})> createCircle(String name) async {
    final j = await api.post('/v1/circles', {'name': name});
    return (id: j['id'] as String, invite: Invite.fromJson(j['invite'] as Json));
  }

  Future<String> joinCircle(String code) async => (await api.post('/v1/circles/join', {'code': code}))['id'] as String;
  Future<void> renameCircle(String id, String name) => api.patch('/v1/circles/$id', {'name': name});
  Future<void> deleteCircle(String id) => api.delete('/v1/circles/$id');
  Future<void> leaveCircle(String id) => api.post('/v1/circles/$id/leave');
  Future<Invite> invite(String id) async => Invite.fromJson(await api.get('/v1/circles/$id/invite'));
  Future<Invite> newInvite(String id) async => Invite.fromJson(await api.post('/v1/circles/$id/invite'));
  Future<void> removeMember(String circleId, String userId) => api.delete('/v1/circles/$circleId/members/$userId');
  Future<void> setRole(String circleId, String userId, String role) => api.patch('/v1/circles/$circleId/members/$userId', {'role': role});
  Future<void> setSharing(String circleId, bool enabled) => api.put('/v1/circles/$circleId/sharing', {'enabled': enabled});

  // ---------------------------------------------------------------- location
  Future<void> uploadLocations(List<Json> points) => api.post('/v1/locations', {'points': points});
  Future<History> history(String circleId, String userId, DateTime from, DateTime to) async => History.fromJson(await api.get(
        '/v1/circles/$circleId/members/$userId/history',
        query: {'from': from.toUtc().toIso8601String(), 'to': to.toUtc().toIso8601String()},
      ));
  Future<void> requestRefresh(String circleId, String userId) => api.post('/v1/circles/$circleId/members/$userId/refresh');
  Future<void> startBubble(String circleId, int radiusM, int hours) => api.post('/v1/circles/$circleId/bubble', {'radiusM': radiusM, 'hours': hours});
  Future<void> popBubble(String circleId) => api.delete('/v1/circles/$circleId/bubble');
  Future<void> checkIn(String circleId, GeoPoint p, {String? placeName, String? message}) => api.post('/v1/circles/$circleId/checkin', {
        'lat': p.lat,
        'lng': p.lng,
        'accuracy': p.accuracy,
        if (placeName != null && placeName.isNotEmpty) 'placeName': placeName,
        if (message != null && message.isNotEmpty) 'message': message,
      });

  // ---------------------------------------------------------------- places
  Future<List<Place>> places(String circleId) async =>
      ((await api.get('/v1/circles/$circleId/places'))['places'] as List).map((p) => Place.fromJson(p as Json)).toList();
  Future<String> addPlace(String circleId, {required String name, required String icon, required double lat, required double lng, String? address, required int radiusM}) async =>
      (await api.post('/v1/circles/$circleId/places', {'name': name, 'icon': icon, 'lat': lat, 'lng': lng, 'address': address, 'radiusM': radiusM}))['id'] as String;
  Future<void> updatePlace(String circleId, String placeId, Json changes) => api.patch('/v1/circles/$circleId/places/$placeId', changes);
  Future<void> deletePlace(String circleId, String placeId) => api.delete('/v1/circles/$circleId/places/$placeId');
  Future<void> setPlaceAlerts(String circleId, String placeId, List<PlaceAlert> alerts) =>
      api.put('/v1/circles/$circleId/places/$placeId/alerts', {'alerts': alerts.map((a) => a.toJson()).toList()});

  // ---------------------------------------------------------------- chat
  Future<List<ChatThread>> threads(String circleId) async =>
      ((await api.get('/v1/circles/$circleId/threads'))['threads'] as List).map((t) => ChatThread.fromJson(t as Json)).toList();
  Future<String> directThread(String circleId, String userId) async => (await api.post('/v1/circles/$circleId/threads/direct', {'userId': userId}))['id'] as String;
  Future<List<ChatMessage>> messages(String threadId, {DateTime? before}) async => ((await api.get(
        '/v1/threads/$threadId/messages',
        query: {if (before != null) 'before': before.toUtc().toIso8601String()},
      ))['messages'] as List)
          .map((m) => ChatMessage.fromJson(m as Json))
          .toList();
  Future<Json> sendMessage(String threadId, String clientId, String body) => api.post('/v1/threads/$threadId/messages', {'clientId': clientId, 'body': body});
  Future<void> markRead(String threadId) => api.post('/v1/threads/$threadId/read');

  // ---------------------------------------------------------------- SOS
  Future<String> triggerSos(GeoPoint? p, {String trigger = 'manual'}) async => (await api.post('/v1/sos', {
        if (p != null) ...{'lat': p.lat, 'lng': p.lng, 'accuracy': p.accuracy},
        'trigger': trigger,
      }))['id'] as String;
  Future<void> cancelSos(String id, {String? pin}) => api.post('/v1/sos/$id/cancel', {'pin': ?pin, 'safe': true});
  Future<List<SosAlert>> activeSos() async => ((await api.get('/v1/sos/active'))['alerts'] as List).map((a) => SosAlert.fromJson(a as Json)).toList();
}
