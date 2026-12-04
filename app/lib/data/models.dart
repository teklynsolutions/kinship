import 'package:cupertino_ui/cupertino_ui.dart' show Color;

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();
double _d(Object? v) => (v as num).toDouble();
double? _dn(Object? v) => v == null ? null : (v as num).toDouble();

Color parseHex(String hex) => Color(int.parse(hex.replaceFirst('#', 'FF'), radix: 16));

enum Tier { free, plus, pro, premier }

Tier parseTier(Object? v) => Tier.values.firstWhere((t) => t.name == v, orElse: () => Tier.free);

class Entitlements {
  const Entitlements({
    required this.historyDays,
    required this.placeAlerts,
    required this.circleMembers,
    required this.crashDetection,
    required this.driverReports,
    required this.emergencyDispatch,
    required this.roadsideAssistance,
    required this.identityProtection,
  });

  factory Entitlements.fromJson(Json j) => Entitlements(
        historyDays: j['historyDays'] as int,
        placeAlerts: j['placeAlerts'] as int,
        circleMembers: j['circleMembers'] as int,
        crashDetection: j['crashDetection'] as bool,
        driverReports: j['driverReports'] as bool,
        emergencyDispatch: j['emergencyDispatch'] as bool,
        roadsideAssistance: j['roadsideAssistance'] as bool,
        identityProtection: j['identityProtection'] as bool,
      );

  final int historyDays;
  final int placeAlerts;
  final int circleMembers;
  final bool crashDetection;
  final bool driverReports;
  final bool emergencyDispatch;
  final bool roadsideAssistance;
  final bool identityProtection;
}

class Me {
  const Me({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.avatarColor,
    required this.phone,
    required this.phoneVerified,
    required this.tier,
    required this.entitlements,
    required this.settings,
    required this.hasSosPin,
  });

  factory Me.fromJson(Json j) => Me(
        id: j['id'] as String,
        email: j['email'] as String,
        firstName: j['firstName'] as String,
        lastName: j['lastName'] as String,
        avatarColor: parseHex(j['avatarColor'] as String),
        phone: j['phone'] as String?,
        phoneVerified: j['phoneVerified'] as bool,
        tier: parseTier(j['tier']),
        entitlements: Entitlements.fromJson(j['entitlements'] as Json),
        settings: (j['settings'] as Json?) ?? const {},
        hasSosPin: j['hasSosPin'] as bool,
      );

  final String id;
  final String email;
  final String firstName;
  final String lastName;
  final Color avatarColor;
  final String? phone;
  final bool phoneVerified;
  final Tier tier;
  final Entitlements entitlements;
  final Json settings;
  final bool hasSosPin;

  String get fullName => [firstName, lastName].where((s) => s.isNotEmpty).join(' ');
  bool setting(String key, {bool fallback = true}) => (settings[key] as bool?) ?? fallback;
}

class CircleSummary {
  const CircleSummary({required this.id, required this.name, required this.role, required this.sharingEnabled, required this.memberCount});

  factory CircleSummary.fromJson(Json j) => CircleSummary(
        id: j['id'] as String,
        name: j['name'] as String,
        role: j['role'] as String,
        sharingEnabled: j['sharingEnabled'] as bool,
        memberCount: j['memberCount'] as int,
      );

  final String id;
  final String name;
  final String role;
  final bool sharingEnabled;
  final int memberCount;
  bool get isAdmin => role == 'admin';
}

enum LocationState { live, paused, bubble, unknown }

class GeoPoint {
  const GeoPoint(this.lat, this.lng, {this.accuracy = 0, this.speed, this.heading});
  final double lat;
  final double lng;
  final double accuracy;
  final double? speed;
  final double? heading;
}

class MemberLocation {
  const MemberLocation({required this.state, this.point, this.bubble, this.bubbleRadiusM, this.bubbleExpiresAt, this.recordedAt, this.since, this.battery, this.charging, this.activity, this.placeId});

  factory MemberLocation.fromJson(Json j) {
    final p = j['point'] as Json?;
    final b = j['bubble'] as Json?;
    return MemberLocation(
      state: LocationState.values.firstWhere((s) => s.name == j['state'], orElse: () => LocationState.unknown),
      point: p == null ? null : GeoPoint(_d(p['lat']), _d(p['lng']), accuracy: _d(p['accuracy']), speed: _dn(p['speed']), heading: _dn(p['heading'])),
      bubble: b == null ? null : GeoPoint(_d(b['lat']), _d(b['lng'])),
      bubbleRadiusM: b == null ? null : _d(b['radiusM']),
      bubbleExpiresAt: b == null ? null : _date(b['expiresAt']),
      recordedAt: _date(j['recordedAt']),
      since: _date(j['since']),
      battery: j['battery'] as int?,
      charging: j['charging'] as bool?,
      activity: j['activity'] as String?,
      placeId: j['placeId'] as String?,
    );
  }

  final LocationState state;
  final GeoPoint? point;
  final GeoPoint? bubble;
  final double? bubbleRadiusM;
  final DateTime? bubbleExpiresAt;
  final DateTime? recordedAt;
  final DateTime? since;
  final int? battery;
  final bool? charging;
  final String? activity;
  final String? placeId;

  /// Where to draw the member on the map, if anywhere.
  GeoPoint? get mapPoint => point ?? bubble;
  bool get isDriving => activity == 'driving' || (point?.speed ?? 0) > 7;
}

class Member {
  const Member({required this.userId, required this.firstName, required this.lastName, required this.avatarColor, required this.role, required this.location});

  factory Member.fromJson(Json j) => Member(
        userId: j['userId'] as String,
        firstName: j['firstName'] as String,
        lastName: j['lastName'] as String,
        avatarColor: parseHex(j['avatarColor'] as String),
        role: j['role'] as String,
        location: MemberLocation.fromJson(j['location'] as Json),
      );

  final String userId;
  final String firstName;
  final String lastName;
  final Color avatarColor;
  final String role;
  final MemberLocation location;

  String get initials => (firstName.isNotEmpty ? firstName[0] : '?') + (lastName.isNotEmpty ? lastName[0] : '');
  String get fullName => [firstName, lastName].where((s) => s.isNotEmpty).join(' ');
}

class CircleDetail {
  const CircleDetail({required this.id, required this.name, required this.role, required this.tier, required this.entitlements, required this.members});

  factory CircleDetail.fromJson(Json j) => CircleDetail(
        id: j['id'] as String,
        name: j['name'] as String,
        role: j['role'] as String,
        tier: parseTier(j['tier']),
        entitlements: Entitlements.fromJson(j['entitlements'] as Json),
        members: (j['members'] as List).map((m) => Member.fromJson(m as Json)).toList(),
      );

  final String id;
  final String name;
  final String role;
  final Tier tier;
  final Entitlements entitlements;
  final List<Member> members;

  bool get isAdmin => role == 'admin';

  CircleDetail withMember(Member m) => CircleDetail(
        id: id,
        name: name,
        role: role,
        tier: tier,
        entitlements: entitlements,
        members: [for (final x in members) x.userId == m.userId ? m : x],
      );
}

class PlaceAlert {
  const PlaceAlert({required this.subjectId, required this.onArrive, required this.onLeave});
  factory PlaceAlert.fromJson(Json j) => PlaceAlert(subjectId: j['subjectId'] as String, onArrive: j['onArrive'] as bool, onLeave: j['onLeave'] as bool);
  final String subjectId;
  final bool onArrive;
  final bool onLeave;
  Json toJson() => {'subjectId': subjectId, 'onArrive': onArrive, 'onLeave': onLeave};
}

class Place {
  const Place({required this.id, required this.name, required this.icon, required this.lat, required this.lng, required this.address, required this.radiusM, required this.membersHere, required this.myAlerts});

  factory Place.fromJson(Json j) => Place(
        id: j['id'] as String,
        name: j['name'] as String,
        icon: j['icon'] as String,
        lat: _d(j['lat']),
        lng: _d(j['lng']),
        address: j['address'] as String?,
        radiusM: j['radiusM'] as int,
        membersHere: (j['membersHere'] as List).cast<String>(),
        myAlerts: (j['myAlerts'] as List).map((a) => PlaceAlert.fromJson(a as Json)).toList(),
      );

  final String id;
  final String name;
  final String icon;
  final double lat;
  final double lng;
  final String? address;
  final int radiusM;
  final List<String> membersHere;
  final List<PlaceAlert> myAlerts;
}

class HistoryPoint {
  const HistoryPoint({required this.lat, required this.lng, required this.at, this.speed, this.battery, this.activity});
  factory HistoryPoint.fromJson(Json j) => HistoryPoint(
        lat: _d(j['lat']),
        lng: _d(j['lng']),
        at: _date(j['at'])!,
        speed: _dn(j['speed']),
        battery: j['battery'] as int?,
        activity: j['activity'] as String?,
      );
  final double lat;
  final double lng;
  final DateTime at;
  final double? speed;
  final int? battery;
  final String? activity;
}

class ActivityEvent {
  const ActivityEvent({required this.kind, required this.at, this.placeId, this.placeName});
  factory ActivityEvent.fromJson(Json j) =>
      ActivityEvent(kind: j['kind'] as String, at: _date(j['at'])!, placeId: j['placeId'] as String?, placeName: j['placeName'] as String?);
  final String kind;
  final DateTime at;
  final String? placeId;
  final String? placeName;
}

class History {
  const History({required this.points, required this.events, required this.limitedTo, required this.paused});
  factory History.fromJson(Json j) => History(
        points: (j['points'] as List).map((p) => HistoryPoint.fromJson(p as Json)).toList(),
        events: (j['events'] as List).map((e) => ActivityEvent.fromJson(e as Json)).toList(),
        limitedTo: _date(j['limitedTo']),
        paused: j['paused'] == true,
      );
  final List<HistoryPoint> points;
  final List<ActivityEvent> events;
  final DateTime? limitedTo;
  final bool paused;
}

class ChatThread {
  const ChatThread({required this.id, required this.kind, required this.memberIds, required this.lastMessageAt, required this.lastMessage, required this.lastSenderId, required this.unread});
  factory ChatThread.fromJson(Json j) {
    final last = j['lastMessage'] as Json?;
    return ChatThread(
      id: j['id'] as String,
      kind: j['kind'] as String,
      memberIds: (j['memberIds'] as List).cast<String>(),
      lastMessageAt: _date(j['lastMessageAt']),
      lastMessage: last?['body'] as String?,
      lastSenderId: last?['senderId'] as String?,
      unread: j['unread'] as int,
    );
  }
  final String id;
  final String kind;
  final List<String> memberIds;
  final DateTime? lastMessageAt;
  final String? lastMessage;
  final String? lastSenderId;
  final int unread;
  bool get isCircle => kind == 'circle';
}

enum SendState { sending, sent, failed }

class ChatMessage {
  const ChatMessage({required this.id, required this.senderId, required this.clientId, required this.body, required this.createdAt, this.state = SendState.sent});
  factory ChatMessage.fromJson(Json j) => ChatMessage(
        id: j['id'] as String,
        senderId: j['senderId'] as String?,
        clientId: j['clientId'] as String,
        body: j['body'] as String,
        createdAt: _date(j['createdAt'])!,
      );
  final String id;
  final String? senderId;
  final String clientId;
  final String body;
  final DateTime createdAt;
  final SendState state;

  ChatMessage copyWith({String? id, SendState? state, DateTime? createdAt}) =>
      ChatMessage(id: id ?? this.id, senderId: senderId, clientId: clientId, body: body, createdAt: createdAt ?? this.createdAt, state: state ?? this.state);
}

class AppNotification {
  const AppNotification({required this.id, required this.kind, required this.title, required this.body, required this.data, required this.readAt, required this.createdAt});
  factory AppNotification.fromJson(Json j) => AppNotification(
        id: j['id'] as String,
        kind: j['kind'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        data: (j['data'] as Json?) ?? const {},
        readAt: _date(j['readAt']),
        createdAt: _date(j['createdAt'])!,
      );
  final String id;
  final String kind;
  final String title;
  final String body;
  final Json data;
  final DateTime? readAt;
  final DateTime createdAt;
}

class DeviceSession {
  const DeviceSession({required this.id, required this.deviceName, required this.platform, required this.lastUsedAt, required this.current});
  factory DeviceSession.fromJson(Json j) => DeviceSession(
        id: j['id'] as String,
        deviceName: j['deviceName'] as String,
        platform: j['platform'] as String,
        lastUsedAt: _date(j['lastUsedAt'])!,
        current: j['current'] as bool,
      );
  final String id;
  final String deviceName;
  final String platform;
  final DateTime lastUsedAt;
  final bool current;
}

class EmergencyContact {
  const EmergencyContact({required this.id, required this.name, this.phone, this.email});
  factory EmergencyContact.fromJson(Json j) =>
      EmergencyContact(id: j['id'] as String, name: j['name'] as String, phone: j['phone'] as String?, email: j['email'] as String?);
  final String id;
  final String name;
  final String? phone;
  final String? email;
}

class SosAlert {
  const SosAlert({required this.id, required this.userId, required this.firstName, required this.trigger, required this.createdAt, required this.mine});
  factory SosAlert.fromJson(Json j) => SosAlert(
        id: j['id'] as String,
        userId: j['userId'] as String,
        firstName: j['firstName'] as String,
        trigger: j['trigger'] as String,
        createdAt: _date(j['createdAt'])!,
        mine: j['mine'] as bool,
      );
  final String id;
  final String userId;
  final String firstName;
  final String trigger;
  final DateTime createdAt;
  final bool mine;
}

class Invite {
  const Invite({required this.code, required this.expiresAt});
  factory Invite.fromJson(Json j) => Invite(code: j['code'] as String, expiresAt: _date(j['expiresAt'])!);
  final String code;
  final DateTime expiresAt;
}
