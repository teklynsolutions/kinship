import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/tokens.dart';
import 'router.dart';
import 'state/providers.dart';
import 'ui/brand.dart';
import 'ui/components.dart';

class KinshipApp extends ConsumerStatefulWidget {
  const KinshipApp({super.key});
  @override
  ConsumerState<KinshipApp> createState() => _KinshipAppState();
}

class _KinshipAppState extends ConsumerState<KinshipApp> with WidgetsBindingObserver {
  late final router = buildRouter(ref);
  bool _obscured = false; // hides content in the app switcher
  bool _locked = false;
  StreamSubscription<Map<String, dynamic>>? _pushTaps;
  StreamSubscription<Object>? _locationRequests;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startServices());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushTaps?.cancel();
    _locationRequests?.cancel();
    super.dispose();
  }

  Future<void> _startServices() async {
    final push = ref.read(pushProvider);
    await push.init();
    push.onLocationRequest = () => ref.read(locationEngineProvider).refreshNow();
    _pushTaps = push.taps.listen(_openFromNotification);
    _locationRequests = ref.read(realtimeProvider).on('location_request').listen((_) => ref.read(locationEngineProvider).refreshNow());
    if (ref.read(authProvider) == AuthStatus.signedIn) await _onSignedIn();
  }

  Future<void> _onSignedIn() async {
    ref.read(realtimeProvider).connect();
    await ref.read(locationEngineProvider).start();
    await ref.read(pushProvider).registerToken();
    try {
      final me = await ref.read(meProvider.future);
      if (mounted && me.setting('appLock', fallback: false)) setState(() => _locked = true);
    } catch (_) {
      // Offline at launch: the lock is enforced on the next resume once settings load.
    }
  }

  void _openFromNotification(Map<String, dynamic> data) {
    final circleId = data['circleId'] as String?;
    final userId = data['userId'] as String?;
    final threadId = data['threadId'] as String?;
    if (threadId != null && circleId != null) {
      router.push('/chat/$circleId/thread/$threadId');
    } else if (circleId != null && userId != null) {
      router.push('/member/$circleId/$userId');
    } else if (circleId != null) {
      ref.read(selectedCircleProvider.notifier).select(circleId);
      router.go('/');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider);
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        setState(() => _obscured = true);
      case AppLifecycleState.paused:
        lock.markBackgrounded();
        unawaited(ref.read(locationEngineProvider).flush());
      case AppLifecycleState.resumed:
        final enabled = ref.read(meProvider).value?.setting('appLock', fallback: false) ?? false;
        setState(() {
          _obscured = false;
          if (enabled && lock.shouldLockOnResume()) _locked = true;
        });
        if (ref.read(authProvider) == AuthStatus.signedIn) {
          unawaited(ref.read(locationEngineProvider).refreshNow());
          ref.invalidate(activeSosProvider);
        }
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (prev, next) {
      if (next == AuthStatus.signedIn && prev != AuthStatus.signedIn) unawaited(_onSignedIn());
      router.refresh();
    });
    final brightness = MediaQuery.platformBrightnessOf(context);
    return CupertinoApp.router(
      title: 'Kinship',
      debugShowCheckedModeBanner: false,
      theme: kinshipTheme(brightness),
      routerConfig: router,
      builder: (context, child) => Stack(children: [
        child ?? const SizedBox.shrink(),
        if (_locked) _LockScreen(onUnlocked: () => setState(() => _locked = false)),
        if (_obscured && !_locked) const _PrivacyCover(),
      ]),
    );
  }
}

/// Covers the UI in the app switcher so locations are not visible in snapshots.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();
  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(color: KColors.background.resolveFrom(context), child: const Center(child: KinshipMark(size: 72))),
      );
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen({required this.onUnlocked});
  final VoidCallback onUnlocked;
  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (await ref.read(appLockProvider).authenticate()) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: KColors.background.resolveFrom(context),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(KSpace.xl),
              child: Column(children: [
                const Spacer(),
                const KinshipMark(size: 72),
                const SizedBox(height: KSpace.lg),
                Text('Kinship is locked', style: KText.title2),
                const SizedBox(height: KSpace.xs),
                Text('Unlock with Face ID, Touch ID or your passcode.', style: KText.body.secondaryIn(context), textAlign: TextAlign.center),
                const Spacer(),
                KButton('Unlock', icon: CupertinoIcons.lock_open_fill, onPressed: _unlock),
              ]),
            ),
          ),
        ),
      );
}
