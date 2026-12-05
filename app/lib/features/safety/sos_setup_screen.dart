import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/patterns.dart';

/// Guided SOS setup: how the help alert works, then a short checklist
/// (emergency contacts, PIN) so the alert is ready before it is needed.
class SosSetupScreen extends ConsumerStatefulWidget {
  const SosSetupScreen({super.key});
  @override
  ConsumerState<SosSetupScreen> createState() => _SosSetupScreenState();
}

class _SosSetupScreenState extends ConsumerState<SosSetupScreen> {
  bool _intro = true;

  static const _slides = [
    KIntroSlide(
      icon: CupertinoIcons.exclamationmark_shield_fill,
      color: CupertinoColors.systemRed,
      title: 'Help, one press away',
      body: 'Use SOS if you feel unsafe, are walking alone at night, or have a medical emergency.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.hand_point_right_fill,
      color: CupertinoColors.systemOrange,
      title: 'Press and hold',
      body: 'Hold the SOS button. A short countdown gives you time to cancel a mistake.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.person_3_fill,
      color: CupertinoColors.systemIndigo,
      title: 'Your people are alerted',
      body: 'Your circles get an urgent notification and your emergency contacts get a text and email with your location.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.number_square_fill,
      color: CupertinoColors.systemGreen,
      title: 'Safe again? Enter your PIN',
      body: 'Your 4-digit PIN cancels the alert, so only you can say you are okay.',
    ),
  ];

  Future<void> _finish() async {
    await runK(context, () => ref.read(repoProvider).updateMe(settings: {'seenSosSetup': true}));
    if (!mounted) return;
    ref.invalidate(meProvider);
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_intro) {
      return KIntroPager(title: 'SOS', slides: _slides, doneLabel: 'Set Up SOS', onDone: () => setState(() => _intro = false));
    }
    final me = ref.watch(meProvider).value;
    final contacts = ref.watch(emergencyContactsProvider).value ?? const <EmergencyContact>[];
    final pinDone = me?.hasSosPin ?? false;
    final contactsDone = contacts.isNotEmpty;
    return KPage(
      title: 'Set Up SOS',
      leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.pop(), child: const Text('Close')),
      bottom: KButton(pinDone && contactsDone ? 'Done' : 'Finish Later', style: pinDone && contactsDone ? KButtonStyle.filled : KButtonStyle.gray, onPressed: _finish),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md + 4, 0, KSpace.md, KSpace.md),
          child: Text('Two quick steps so your help alert reaches the right people.', style: KText.subhead.secondaryIn(context)),
        ),
        KSection(
          footer: 'Add people outside your circle too, like a neighbor or a relative nearby.',
          children: [
            KRow(
              leading: _Check(done: contactsDone, step: 1),
              title: 'Add Emergency Contacts',
              subtitle: contactsDone ? '${contacts.length} added' : 'They get a text and email with your location',
              onTap: () => context.push('/settings/emergency-contacts'),
            ),
            KRow(
              leading: _Check(done: pinDone, step: 2),
              title: pinDone ? 'SOS PIN Set' : 'Create Your SOS PIN',
              subtitle: 'Needed to cancel an active alert',
              onTap: () => context.push('/settings/privacy'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.done, required this.step});
  final bool done;
  final int step;

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: done ? green : KColors.brandSoft.resolveFrom(context), shape: BoxShape.circle),
      alignment: Alignment.center,
      child: done
          ? const Icon(CupertinoIcons.checkmark_alt, color: CupertinoColors.white, size: 18, semanticLabel: 'Done')
          : Text('$step', style: KText.headline.copyWith(color: brand)),
    );
  }
}
