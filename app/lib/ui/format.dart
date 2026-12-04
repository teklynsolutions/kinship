import 'package:geocoding/geocoding.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'Now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} hr ago';
  if (d.inDays < 7) return DateFormat.E().add_jm().format(t);
  return DateFormat.MMMd().format(t);
}

String clock(DateTime t) => DateFormat.jm().format(t);

String speedText(double metersPerSecond, {bool imperial = false}) =>
    imperial ? '${(metersPerSecond * 2.23694).round()} mph' : '${(metersPerSecond * 3.6).round()} km/h';

String distanceText(double meters, {bool imperial = false}) {
  if (imperial) {
    final miles = meters / 1609.34;
    return miles < 0.1 ? '${(meters * 3.28084).round()} ft' : '${miles.toStringAsFixed(miles < 10 ? 1 : 0)} mi';
  }
  return meters < 1000 ? '${meters.round()} m' : '${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)} km';
}

final _geocoder = Geocoding();
final _addressCache = <String, Future<String?>>{};

/// Street-level address from the phone's own geocoder (Apple / Google on-device
/// services). Free, and coordinates never go to a third-party geocoding API we pay for.
Future<String?> addressFor(double lat, double lng) {
  final key = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
  return _addressCache.putIfAbsent(key, () async {
    try {
      final marks = await _geocoder.placemarkFromCoordinates(lat, lng);
      if (marks.isEmpty) return null;
      final p = marks.first;
      final street = <String?>[p.subThoroughfare, p.thoroughfare].whereType<String>().where((s) => s.isNotEmpty).join(' ');
      final parts = <String?>[if (street.isNotEmpty) street else p.name, p.locality].whereType<String>().where((s) => s.isNotEmpty);
      return parts.join(', ');
    } catch (_) {
      _addressCache.remove(key);
      return null;
    }
  });
}

String activityLabel(String? a) => switch (a) {
      'driving' => 'Driving',
      'cycling' => 'Biking',
      'running' => 'Running',
      'walking' => 'Walking',
      _ => '',
    };

/// The one-line status under a member's name, e.g. "At Home · since 3:15 PM".
String memberStatus(Member m, Map<String, Place> places, {bool imperial = false}) {
  final l = m.location;
  switch (l.state) {
    case LocationState.paused:
      return 'Location sharing paused';
    case LocationState.bubble:
      return 'In a Bubble · approximate area';
    case LocationState.unknown:
      return 'Location not available yet';
    case LocationState.live:
      final place = l.placeId == null ? null : places[l.placeId];
      if (l.isDriving && l.point?.speed != null) return 'Driving · ${speedText(l.point!.speed!, imperial: imperial)}';
      if (place != null) return 'At ${place.name} · since ${clock(l.since ?? l.recordedAt!)}';
      return 'Updated ${timeAgo(l.recordedAt!).toLowerCase()}';
  }
}

/// Local emergency number for the phone's region (falls back to 112, which
/// GSM phones route to the local service in most countries).
String emergencyNumber() {
  final country = Intl.getCurrentLocale().split(RegExp('[_-]')).last.toUpperCase();
  return switch (country) {
    'US' || 'CA' || 'MX' => '911',
    'GB' => '999',
    'AU' => '000',
    'NZ' => '111',
    _ => '112',
  };
}
