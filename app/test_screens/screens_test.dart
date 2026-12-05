// Renders key screens to PNGs for design review:
//   flutter test test_screens --update-goldens
// Output: docs/screenshots/*.png (repository root).
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinship/core/theme/app_theme.dart';
import 'package:kinship/core/theme/tokens.dart';
import 'package:kinship/data/models.dart';
import 'package:kinship/features/auth/auth_screens.dart';
import 'package:kinship/features/membership/membership_tab.dart';
import 'package:kinship/features/safety/safety_tab.dart';
import 'package:kinship/features/safety/sos_setup_screen.dart';
import 'package:kinship/features/settings/settings_screens.dart';
import 'package:kinship/state/providers.dart';

Future<void> _loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    inter.addFont(File('/usr/share/fonts/opentype/inter/Inter-$w.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await inter.load();
  final home = Platform.environment['HOME'];
  final icons = Directory('$home/.pub-cache/hosted/pub.dev').listSync().whereType<Directory>().firstWhere((d) => d.path.contains('cupertino_icons-'));
  final loader = FontLoader('packages/cupertino_icons/CupertinoIcons')
    ..addFont(File('${icons.path}/assets/CupertinoIcons.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
  await loader.load();
  KText.debugFamily = 'Inter';
}

final _me = Me.fromJson({
  'id': 'me', 'email': 'maya@example.com', 'firstName': 'Maya', 'lastName': 'Chen', 'avatarColor': '#FF375F', 'phone': '+14155550123',
  'phoneVerified': true, 'tier': 'free', 'hasSosPin': true, 'settings': <String, dynamic>{},
  'entitlements': {'historyDays': 2, 'placeAlerts': 2, 'circleMembers': 10, 'crashDetection': false, 'driverReports': false, 'emergencyDispatch': false, 'roadsideAssistance': false, 'identityProtection': false},
});

Future<void> _shot(WidgetTester tester, String name, Widget screen, {Brightness brightness = Brightness.light}) async {
  tester.view.physicalSize = const Size(1179, 2556); // iPhone 15 Pro
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      meProvider.overrideWith((ref) async => _me),
      circlesProvider.overrideWith((ref) async => [
            CircleSummary.fromJson({'id': 'c1', 'name': 'Family', 'role': 'admin', 'sharingEnabled': true, 'memberCount': 4}),
            CircleSummary.fromJson({'id': 'c2', 'name': 'Roommates', 'role': 'member', 'sharingEnabled': true, 'memberCount': 3}),
          ]),
      emergencyContactsProvider.overrideWith((ref) async => [const EmergencyContact(id: 'e1', name: 'Grandma Rose', phone: '+14155550199')]),
      activeSosProvider.overrideWith((ref) async => const <SosAlert>[]),
    ],
    child: MediaQuery(
      data: MediaQueryData(size: const Size(393, 852), devicePixelRatio: 3, padding: const EdgeInsets.only(top: 59, bottom: 34), platformBrightness: brightness),
      child: CupertinoApp(debugShowCheckedModeBanner: false, theme: kinshipTheme(brightness), home: screen),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 500));
  await expectLater(find.byType(CupertinoApp), matchesGoldenFile('../../docs/screenshots/$name.png'));
}

void main() {
  setUpAll(_loadFonts);
  testWidgets('welcome', (t) => _shot(t, 'welcome', const WelcomeScreen()));
  testWidgets('sign-in', (t) => _shot(t, 'sign-in', const SignInScreen()));
  testWidgets('safety', (t) => _shot(t, 'safety', const SafetyTab()));
  testWidgets('safety-dark', (t) => _shot(t, 'safety-dark', const SafetyTab(), brightness: Brightness.dark));
  testWidgets('membership', (t) => _shot(t, 'membership', const MembershipTab()));
  testWidgets('settings', (t) => _shot(t, 'settings', const SettingsScreen()));
  testWidgets('sos', (t) => _shot(t, 'sos', const SosScreen()));
  testWidgets('sos-setup', (t) => _shot(t, 'sos-setup', const SosSetupScreen()));
}
