import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';
import '../../ui/patterns.dart';

/// Safety dashboard: SOS first, then quick tiles, then grouped cards for
/// driving, digital and on-the-road safety. Paid features show the plan that
/// unlocks them instead of being hidden.
class SafetyTab extends ConsumerWidget {
  const SafetyTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final contacts = ref.watch(emergencyContactsProvider).value ?? const <EmergencyContact>[];
    final sos = ref.watch(activeSosProvider).value ?? const <SosAlert>[];
    final mine = sos.where((a) => a.mine).firstOrNull;
    final ent = me?.entitlements;
    final setupNeeded = me != null && (!me.hasSosPin || contacts.isEmpty);
    final driveDetection = me?.setting('driveDetection') ?? true;

    Widget plan(bool included, String name) => included ? const KPlanBadge('Included', locked: false) : KPlanBadge(name);

    return KPage(
      title: 'Safety',
      children: [
        for (final a in sos.where((a) => !a.mine))
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.md),
            child: KCard(
              child: Row(children: [
                Icon(CupertinoIcons.exclamationmark_triangle_fill, color: CupertinoColors.systemRed.resolveFrom(context), size: 28),
                const SizedBox(width: KSpace.sm),
                Expanded(child: Text('${a.firstName} sent a help alert ${timeAgo(a.createdAt).toLowerCase()}', style: KText.headline)),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: _SosButton(active: mine, onTap: () => context.push('/sos')),
        ),
        if (setupNeeded && mine == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.sm, KSpace.md, 0),
            child: KCard(
              onTap: () => context.push('/sos/setup'),
              child: Row(children: [
                Icon(CupertinoIcons.sparkles, color: KColors.brand.resolveFrom(context)),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Finish setting up SOS', style: KText.headline),
                    Text('Add emergency contacts and a PIN. Takes a minute.', style: KText.footnote.secondaryIn(context)),
                  ]),
                ),
                Icon(CupertinoIcons.chevron_right, size: 14, color: KColors.tertiaryLabel.resolveFrom(context)),
              ]),
            ),
          ),
        const SizedBox(height: KSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: Row(children: [
            Expanded(
              child: _Tile(
                icon: CupertinoIcons.person_2_fill,
                color: CupertinoColors.systemPink,
                title: 'Emergency Contacts',
                value: '${contacts.length}',
                caption: contacts.length == 1 ? 'Contact added' : 'Contacts added',
                onTap: () => context.push('/settings/emergency-contacts'),
              ),
            ),
            const SizedBox(width: KSpace.sm),
            Expanded(
              child: _Tile(
                icon: CupertinoIcons.bell_fill,
                color: CupertinoColors.systemOrange,
                title: 'Alerts',
                value: '${sos.length}',
                caption: sos.isEmpty ? 'No active alerts' : 'Active now',
                onTap: () => context.push('/notifications'),
              ),
            ),
          ]),
        ),
        const KSectionTitle('Driving Safety'),
        KDashCard(children: [
          KDashRow(
            icon: CupertinoIcons.car_fill,
            iconColor: CupertinoColors.systemBlue,
            title: 'Drive Detection',
            subtitle: 'Shows "Driving" and speed to your circle',
            trailing: CupertinoSwitch(
              value: driveDetection,
              activeTrackColor: KColors.brand.resolveFrom(context),
              onChanged: (v) => runK(context, () async {
                await ref.read(repoProvider).updateMe(settings: {'driveDetection': v});
                ref.invalidate(meProvider);
              }),
            ),
          ),
          KDashRow(
            icon: CupertinoIcons.car_detailed,
            iconColor: CupertinoColors.systemOrange,
            title: 'Crash Detection',
            badge: plan(ent?.crashDetection ?? false, 'Plus'),
            subtitle: (ent?.crashDetection ?? false) ? 'Arrives in the next update' : 'Get help automatically after a crash',
            onTap: () => context.go('/membership'),
          ),
          KDashRow(
            icon: CupertinoIcons.phone_fill,
            iconColor: CupertinoColors.systemRed,
            title: 'Emergency Dispatch',
            badge: plan(ent?.emergencyDispatch ?? false, 'Pro'),
            subtitle: 'Trained agents send help to your location',
            onTap: () => context.go('/membership'),
          ),
        ]),
        const SizedBox(height: KSpace.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: KCard(
            onTap: () => context.push('/driving'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Weekly Driver Report', style: KText.headline)),
                plan(ent?.driverReports ?? false, 'Pro'),
              ]),
              const SizedBox(height: 2),
              Text('Trips, top speed, hard braking and phone use. Coming in the next update.', style: KText.footnote.secondaryIn(context)),
              const SizedBox(height: KSpace.sm),
              const Row(children: [
                Expanded(child: KStatTile(value: '—', label: 'Total drives', locked: true)),
                SizedBox(width: KSpace.xs),
                Expanded(child: KStatTile(value: '—', label: 'Top speed', locked: true)),
                SizedBox(width: KSpace.xs),
                Expanded(child: KStatTile(value: '—', label: 'Distance', locked: true)),
              ]),
            ]),
          ),
        ),
        const KSectionTitle('Digital Safety'),
        KDashCard(children: [
          KDashRow(
            icon: CupertinoIcons.lock_shield_fill,
            iconColor: CupertinoColors.systemIndigo,
            title: 'Identity Theft Protection',
            badge: plan(ent?.identityProtection ?? false, 'Plus'),
            subtitle: 'Breach alerts and reimbursement',
            onTap: () => context.go('/membership'),
          ),
        ]),
        const KSectionTitle('Help Nearby'),
        KDashCard(children: [
          KDashRow(
            icon: CupertinoIcons.wrench_fill,
            iconColor: CupertinoColors.systemGrey,
            title: 'Roadside Assistance',
            badge: plan(ent?.roadsideAssistance ?? false, 'Pro'),
            subtitle: 'Towing, flat tires, lockouts',
            onTap: () => context.go('/membership'),
          ),
          KDashRow(
            icon: CupertinoIcons.phone_circle_fill,
            iconColor: CupertinoColors.systemGreen,
            title: 'Call Emergency Services',
            trailing: const SizedBox.shrink(),
            onTap: () => _callEmergency(context),
          ),
        ]),
      ],
    );
  }

  Future<void> _callEmergency(BuildContext context) async {
    if (await confirmK(context, title: 'Call emergency services?', message: 'This calls your local emergency number.', action: 'Call')) {
      await launchUrl(Uri.parse('tel:${emergencyNumber()}'));
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.color, required this.title, required this.value, required this.caption, required this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = CupertinoDynamicColor.resolve(color, context);
    return Semantics(
      button: true,
      label: '$title, $value $caption',
      excludeSemantics: true,
      child: KCard(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: KText.footnote.semibold, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: KSpace.xs),
          Text(value, style: KText.title1),
          Text(caption, style: KText.caption1.secondaryIn(context)),
        ]),
      ),
    );
  }
}

class _SosButton extends StatelessWidget {
  const _SosButton({required this.active, required this.onTap});
  final SosAlert? active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final red = CupertinoColors.systemRed.resolveFrom(context);
    return Semantics(
      button: true,
      label: active != null ? 'Help alert active. Open to cancel' : 'Send a help alert',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.heavyImpact();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.all(KSpace.lg),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [red, Color.lerp(red, const Color(0xFF000000), 0.15)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(KRadius.xl),
            boxShadow: [BoxShadow(color: red.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8))],
          ),
          child: Row(children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: CupertinoColors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Text('SOS', style: KText.title3.copyWith(color: CupertinoColors.white, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: KSpace.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(active != null ? 'Help alert is active' : 'Send a help alert', style: KText.title3.copyWith(color: CupertinoColors.white)),
                const SizedBox(height: 2),
                Text(
                  active != null ? 'Your circle and contacts were alerted. Tap to cancel when safe.' : 'Alerts your circles and emergency contacts with your exact location.',
                  style: KText.subhead.copyWith(color: CupertinoColors.white.withValues(alpha: 0.9)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Full-screen SOS. Press and hold to arm, then a short countdown that can be
/// cancelled, then alerts go out. Cancelling an active alert needs the SOS PIN.
class SosScreen extends ConsumerStatefulWidget {
  const SosScreen({super.key});
  @override
  ConsumerState<SosScreen> createState() => _SosScreenState();
}

enum _Phase { idle, holding, countdown, sending, active }

class _SosScreenState extends ConsumerState<SosScreen> with SingleTickerProviderStateMixin {
  late final _hold = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  _Phase _phase = _Phase.idle;
  int _seconds = 5;
  Timer? _timer;
  String? _sosId;

  @override
  void initState() {
    super.initState();
    _hold.addStatusListener((s) {
      if (s == AnimationStatus.completed) _startCountdown();
    });
    final mine = ref.read(activeSosProvider).value?.where((a) => a.mine).firstOrNull;
    if (mine != null) {
      _sosId = mine.id;
      _phase = _Phase.active;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hold.dispose();
    super.dispose();
  }

  void _startCountdown() {
    HapticFeedback.heavyImpact();
    final settingSeconds = (ref.read(meProvider).value?.settings['sosCountdownSeconds'] as int?) ?? 5;
    setState(() {
      _phase = _Phase.countdown;
      _seconds = settingSeconds;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      HapticFeedback.mediumImpact();
      if (_seconds <= 1) {
        t.cancel();
        _send();
      } else {
        setState(() => _seconds--);
      }
    });
  }

  Future<void> _send() async {
    setState(() => _phase = _Phase.sending);
    final p = await ref.read(locationEngineProvider).refreshNow();
    try {
      final id = await ref.read(repoProvider).triggerSos(p);
      ref.invalidate(activeSosProvider);
      HapticFeedback.heavyImpact();
      setState(() {
        _sosId = id;
        _phase = _Phase.active;
      });
    } catch (e) {
      setState(() => _phase = _Phase.idle);
      if (mounted) await showKAlert(context, title: 'Alert not sent', message: '${errorText(e)}\n\nIf you are in danger, call emergency services now.');
    }
  }

  void _abort() {
    _timer?.cancel();
    _hold.reset();
    setState(() => _phase = _Phase.idle);
  }

  Future<void> _cancelActive() async {
    final me = ref.read(meProvider).value;
    String? pin;
    if (me?.hasSosPin ?? false) {
      pin = await _askPin();
      if (pin == null) return;
    }
    if (!mounted) return;
    final ok = await runK(context, () => ref.read(repoProvider).cancelSos(_sosId!, pin: pin));
    if (ok && mounted) {
      ref.invalidate(activeSosProvider);
      showKToast(context, 'Your circle knows you are safe');
      context.pop();
    }
  }

  Future<String?> _askPin() {
    final c = TextEditingController();
    return showCupertinoDialog<String>(
      context: context,
      builder: (d) => CupertinoAlertDialog(
        title: const Text('Enter your SOS PIN'),
        content: Padding(
          padding: const EdgeInsets.only(top: KSpace.sm),
          child: CupertinoTextField(controller: c, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, textAlign: TextAlign.center),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(d), child: const Text('Back')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(d, c.text), child: const Text("I'm Safe")),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final red = CupertinoColors.systemRed.resolveFrom(context);
    final contacts = ref.watch(emergencyContactsProvider).value?.length ?? 0;
    final (title, subtitle) = switch (_phase) {
      _Phase.idle => ('Press and hold', 'Hold the button to send a help alert to your circles${contacts > 0 ? ' and $contacts emergency contact${contacts == 1 ? '' : 's'}' : ''}.'),
      _Phase.holding => ('Keep holding…', 'Release to cancel.'),
      _Phase.countdown => ('Sending in $_seconds', 'Tap Cancel if this was a mistake.'),
      _Phase.sending => ('Sending alert…', 'Getting your exact location.'),
      _Phase.active => ('Help is on the way', 'Your circles and contacts have your live location. Stay where you are if it is safe.'),
    };
    return CupertinoPageScaffold(
      backgroundColor: _phase == _Phase.active || _phase == _Phase.countdown ? red : KColors.background.resolveFrom(context),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(children: [
            Align(
              alignment: Alignment.centerLeft,
              child: _phase == _Phase.idle ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.pop(), child: const Text('Close')) : const SizedBox(height: 44),
            ),
            const Spacer(),
            Text(title, style: KText.largeTitle.copyWith(color: _phase.index >= 3 || _phase == _Phase.countdown ? CupertinoColors.white : null), textAlign: TextAlign.center),
            const SizedBox(height: KSpace.sm),
            Text(subtitle, style: KText.body.copyWith(color: _phase.index >= 3 || _phase == _Phase.countdown ? CupertinoColors.white : KColors.secondaryLabel.resolveFrom(context)), textAlign: TextAlign.center),
            const Spacer(),
            if (_phase == _Phase.idle || _phase == _Phase.holding)
              GestureDetector(
                onLongPressStart: (_) {
                  HapticFeedback.mediumImpact();
                  setState(() => _phase = _Phase.holding);
                  _hold.forward(from: 0);
                },
                onLongPressEnd: (_) {
                  if (_hold.status != AnimationStatus.completed) _abort();
                },
                child: Semantics(
                  button: true,
                  label: 'Press and hold to send SOS',
                  child: AnimatedBuilder(
                    animation: _hold,
                    builder: (c, _) => SizedBox(
                      width: 220,
                      height: 220,
                      child: Stack(alignment: Alignment.center, children: [
                        SizedBox.expand(child: CustomPaint(painter: _RingPainter(progress: _hold.value, color: red))),
                        Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(color: red, shape: BoxShape.circle, boxShadow: [BoxShadow(color: red.withValues(alpha: 0.45), blurRadius: 40)]),
                          alignment: Alignment.center,
                          child: Text('SOS', style: KText.largeTitle.copyWith(color: CupertinoColors.white, fontSize: 48, fontWeight: FontWeight.w800)),
                        ),
                      ]),
                    ),
                  ),
                ),
              )
            else if (_phase == _Phase.sending)
              const CupertinoActivityIndicator(radius: 20, color: CupertinoColors.white),
            const Spacer(),
            if (_phase == _Phase.countdown)
              _WhiteButton(label: 'Cancel', onTap: _abort)
            else if (_phase == _Phase.active) ...[
              _WhiteButton(label: "I'm Safe", onTap: _cancelActive),
              CupertinoButton(
                onPressed: () => launchUrl(Uri.parse('tel:${emergencyNumber()}')),
                child: Text('Call Emergency Services', style: KText.headline.copyWith(color: CupertinoColors.white)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _WhiteButton extends StatelessWidget {
  const _WhiteButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 54,
          width: double.infinity,
          decoration: BoxDecoration(color: CupertinoColors.white, borderRadius: BorderRadius.circular(14)),
          alignment: Alignment.center,
          child: Text(label, style: KText.headline.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = color.withValues(alpha: 0.15);
    canvas.drawArc(rect.deflate(4), 0, 6.283, false, track);
    canvas.drawArc(rect.deflate(4), -1.5708, 6.283 * progress, false, track..color = color..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}
