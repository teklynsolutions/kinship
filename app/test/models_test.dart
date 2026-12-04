import 'package:flutter_test/flutter_test.dart';
import 'package:kinship/data/models.dart';
import 'package:kinship/ui/format.dart';

Map<String, dynamic> member(Map<String, dynamic> location) => {
      'userId': 'u1',
      'firstName': 'Leo',
      'lastName': 'Park',
      'avatarColor': '#5E5CE6',
      'role': 'member',
      'location': location,
    };

void main() {
  test('parses a live member and builds a place status', () {
    final m = Member.fromJson(member({
      'state': 'live',
      'point': {'lat': 37.7, 'lng': -122.4, 'accuracy': 10, 'speed': 0, 'heading': null},
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
      'since': DateTime(2026, 1, 1, 15, 15).toUtc().toIso8601String(),
      'battery': 54,
      'charging': false,
      'activity': 'still',
      'placeId': 'p1',
    }));
    expect(m.initials, 'LP');
    expect(m.location.state, LocationState.live);
    final home = Place.fromJson({
      'id': 'p1', 'name': 'Home', 'icon': 'home', 'lat': 37.7, 'lng': -122.4, 'address': null, 'radiusM': 150, 'membersHere': ['u1'], 'myAlerts': <dynamic>[],
    });
    expect(memberStatus(m, {'p1': home}), startsWith('At Home · since'));
  });

  test('paused and bubble members never expose a point', () {
    final paused = Member.fromJson(member({'state': 'paused'}));
    expect(paused.location.mapPoint, isNull);
    expect(memberStatus(paused, const {}), 'Location sharing paused');

    final bubble = Member.fromJson(member({
      'state': 'bubble',
      'bubble': {'lat': 1.0, 'lng': 2.0, 'radiusM': 2000, 'expiresAt': DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String()},
    }));
    expect(bubble.location.point, isNull);
    expect(bubble.location.mapPoint, isNotNull);
  });

  test('driving status uses the chosen units', () {
    final m = Member.fromJson(member({
      'state': 'live',
      'point': {'lat': 0, 'lng': 0, 'accuracy': 5, 'speed': 20, 'heading': 90},
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
      'activity': 'driving',
    }));
    expect(memberStatus(m, const {}), 'Driving · 72 km/h');
    expect(memberStatus(m, const {}, imperial: true), 'Driving · 45 mph');
  });

  test('formats distances', () {
    expect(distanceText(150), '150 m');
    expect(distanceText(2500), '2.5 km');
    expect(distanceText(1609.34 * 3, imperial: true), '3.0 mi');
  });
}
