import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/auth/auth_screens.dart';
import 'features/chat/chat_screens.dart';
import 'features/circles/bubble_intro_screen.dart';
import 'features/circles/circle_settings_screen.dart';
import 'features/circles/circle_setup_screens.dart';
import 'features/circles/member_detail_screen.dart';
import 'features/driving/driving_tab.dart';
import 'features/home/home_shell.dart';
import 'features/home/location_tab.dart';
import 'features/membership/membership_tab.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/places/place_screens.dart';
import 'features/places/places_list_screen.dart';
import 'features/safety/safety_tab.dart';
import 'features/safety/sos_setup_screen.dart';
import 'features/settings/settings_screens.dart';
import 'state/providers.dart';

Page<void> _page(Widget child, GoRouterState s) => CupertinoPage<void>(key: s.pageKey, child: child);
Page<void> _modal(Widget child, GoRouterState s) => CupertinoPage<void>(key: s.pageKey, fullscreenDialog: true, child: child);

const _publicPaths = {'/welcome', '/sign-in', '/sign-up', '/verify', '/forgot'};

GoRouter buildRouter(WidgetRef ref) {
  GoRoute r(String path, Widget Function(GoRouterState s) build, {bool modal = false}) =>
      GoRoute(path: path, pageBuilder: (c, s) => (modal ? _modal : _page)(build(s), s));

  return GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final signedIn = ref.read(authProvider) == AuthStatus.signedIn;
      final public = _publicPaths.contains(state.matchedLocation);
      if (!signedIn && !public) return '/welcome';
      if (signedIn && public) return '/';
      return null;
    },
    routes: [
      r('/welcome', (_) => const WelcomeScreen()),
      r('/sign-in', (_) => const SignInScreen()),
      r('/sign-up', (_) => const SignUpScreen()),
      r('/verify', (s) => VerifyEmailScreen(email: s.uri.queryParameters['email'] ?? '')),
      r('/forgot', (_) => const ForgotPasswordScreen()),
      r('/onboarding', (_) => const OnboardingScreen()),
      StatefulShellRoute.indexedStack(
        builder: (c, s, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [r('/', (_) => const LocationTab())]),
          StatefulShellBranch(routes: [r('/safety', (_) => const SafetyTab())]),
          StatefulShellBranch(routes: [r('/membership', (_) => const MembershipTab())]),
        ],
      ),
      r('/driving', (_) => const DrivingTab()),
      r('/bubble/:circleId', (s) => BubbleIntroScreen(circleId: s.pathParameters['circleId']!), modal: true),
      r('/sos/setup', (_) => const SosSetupScreen(), modal: true),
      r('/places/:circleId', (s) => PlacesListScreen(circleId: s.pathParameters['circleId']!), modal: true),
      r('/circles/setup', (_) => const CircleSetupScreen()),
      r('/circles/create', (_) => const CreateCircleScreen(), modal: true),
      r('/circles/join', (_) => const JoinCircleScreen(), modal: true),
      r('/circles/:id/invite', (s) => InviteScreen(circleId: s.pathParameters['id']!, isNew: s.uri.queryParameters['new'] == '1')),
      r('/circles/:id/settings', (s) => CircleSettingsScreen(circleId: s.pathParameters['id']!)),
      r('/member/:circleId/:userId', (s) => MemberDetailScreen(circleId: s.pathParameters['circleId']!, userId: s.pathParameters['userId']!)),
      r('/places/:circleId/new', (s) => PlaceEditorScreen(circleId: s.pathParameters['circleId']!, suggestedName: s.uri.queryParameters['name'], suggestedIcon: s.uri.queryParameters['icon']), modal: true),
      r('/places/:circleId/:placeId', (s) => PlaceDetailScreen(circleId: s.pathParameters['circleId']!, placeId: s.pathParameters['placeId']!)),
      r('/places/:circleId/:placeId/edit', (s) => PlaceEditorScreen(circleId: s.pathParameters['circleId']!, placeId: s.pathParameters['placeId']), modal: true),
      r('/chat/:circleId', (s) => ThreadListScreen(circleId: s.pathParameters['circleId']!)),
      r('/chat/:circleId/thread/:threadId', (s) => ChatScreen(circleId: s.pathParameters['circleId']!, threadId: s.pathParameters['threadId']!)),
      r('/settings', (_) => const SettingsScreen()),
      r('/settings/account', (_) => const AccountScreen()),
      r('/settings/privacy', (_) => const PrivacySecurityScreen()),
      r('/settings/sharing', (_) => const LocationSharingScreen()),
      r('/settings/notifications', (_) => const NotificationSettingsScreen()),
      r('/settings/devices', (_) => const DevicesScreen()),
      r('/settings/emergency-contacts', (_) => const EmergencyContactsScreen()),
      r('/notifications', (_) => const NotificationsScreen()),
      r('/sos', (_) => const SosScreen(), modal: true),
    ],
  );
}
