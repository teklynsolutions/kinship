import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../core/location/location_engine.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';

/// Explains, then asks for, the permissions the product depends on.
/// Each prompt is preceded by a plain-language reason (Apple review requires this).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  LocationPermissionState? _location;

  Future<void> _askLocation() async {
    final s = await ref.read(locationEngineProvider).requestPermission();
    setState(() => _location = s);
    if (s == LocationPermissionState.granted || s == LocationPermissionState.foregroundOnly) {
      await ref.read(locationEngineProvider).start();
      setState(() => _step = 1);
    }
  }

  Future<void> _askNotifications() async {
    await ref.read(pushProvider).requestPermission();
    if (!mounted) return;
    final circles = await ref.read(circlesProvider.future);
    if (!mounted) return;
    context.go(circles.isEmpty ? '/circles/setup' : '/');
  }

  @override
  Widget build(BuildContext context) {
    final steps = [
      _Step(
        icon: CupertinoIcons.location_fill,
        color: CupertinoColors.systemBlue,
        title: 'Share your location',
        body:
            'Kinship shares your location only with circles you join, so they can see you on the map and know when you arrive or leave places.\n\nChoose "Always" so arrival alerts and SOS work when the app is closed. You can pause sharing anytime.',
        primary: KButton('Allow Location', onPressed: _askLocation),
        footer: switch (_location) {
          LocationPermissionState.deniedForever || LocationPermissionState.denied => _Hint(
              'Location is off for Kinship. Turn it on in Settings to share with your circle.',
              action: KButton('Open Settings', style: KButtonStyle.tinted, onPressed: Geolocator.openAppSettings),
            ),
          LocationPermissionState.servicesOff => _Hint('Location Services are off on this phone.', action: KButton('Open Settings', style: KButtonStyle.tinted, onPressed: Geolocator.openLocationSettings)),
          _ => null,
        },
        skip: () => setState(() => _step = 1),
      ),
      _Step(
        icon: CupertinoIcons.bell_fill,
        color: CupertinoColors.systemRed,
        title: 'Stay in the loop',
        body: 'Get notified when someone arrives home, sends a message, or needs help. Emergency alerts can break through Do Not Disturb.',
        primary: KButton('Allow Notifications', onPressed: _askNotifications),
        skip: _askNotifications,
      ),
    ];
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      child: SafeArea(child: AnimatedSwitcher(duration: KMotion.normal, child: KeyedSubtree(key: ValueKey(_step), child: steps[_step]))),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.color, required this.title, required this.body, required this.primary, required this.skip, this.footer});
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget primary;
  final VoidCallback skip;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(KSpace.xl),
      child: Column(children: [
        const Spacer(),
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(color: CupertinoDynamicColor.resolve(color, context).withValues(alpha: 0.14), shape: BoxShape.circle),
          child: Icon(icon, size: 44, color: CupertinoDynamicColor.resolve(color, context)),
        ),
        const SizedBox(height: KSpace.xl),
        Text(title, style: KText.title1, textAlign: TextAlign.center),
        const SizedBox(height: KSpace.sm),
        Text(body, style: KText.body.secondaryIn(context), textAlign: TextAlign.center),
        if (footer != null) ...[const SizedBox(height: KSpace.lg), footer!],
        const Spacer(flex: 2),
        primary,
        KButton('Not Now', style: KButtonStyle.plain, onPressed: skip),
      ]),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text, {required this.action});
  final String text;
  final Widget action;
  @override
  Widget build(BuildContext context) => KCard(
        child: Column(children: [Text(text, style: KText.subhead, textAlign: TextAlign.center), const SizedBox(height: KSpace.sm), action]),
      );
}
