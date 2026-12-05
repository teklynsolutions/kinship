import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/patterns.dart';

/// Start a Bubble: a short explainer the first time, then size and duration.
class BubbleIntroScreen extends ConsumerStatefulWidget {
  const BubbleIntroScreen({super.key, required this.circleId});
  final String circleId;

  @override
  ConsumerState<BubbleIntroScreen> createState() => _BubbleIntroScreenState();
}

class _BubbleIntroScreenState extends ConsumerState<BubbleIntroScreen> {
  late bool _showIntro = !(ref.read(meProvider).value?.setting('seenBubbleIntro', fallback: false) ?? false);
  double _radius = 2000;
  int _hours = 2;

  static const _slides = [
    KIntroSlide(
      icon: CupertinoIcons.circle_grid_hex_fill,
      color: CupertinoColors.systemTeal,
      title: 'Share just a general area',
      body: 'A Bubble shows your circle a rough area instead of your exact spot, for a few hours.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.timer_fill,
      color: CupertinoColors.systemIndigo,
      title: 'Choose how big and how long',
      body: 'Set the size of your Bubble and when it ends. You can end it early at any time.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.eye_slash_fill,
      color: CupertinoColors.systemGreen,
      title: 'Your history stays private',
      body: 'While your Bubble is on, this circle cannot see your trail for that time.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.exclamationmark_shield_fill,
      color: CupertinoColors.systemRed,
      title: 'Safety always comes first',
      body: 'If you send an SOS, your Bubble ends and your circle sees your exact location.',
    ),
    KIntroSlide(
      icon: CupertinoIcons.chat_bubble_2_fill,
      color: CupertinoColors.systemBlue,
      eyebrow: 'Tip',
      title: 'Give your circle a heads-up',
      body: 'Send a quick message in your circle chat so nobody worries.',
    ),
  ];

  Future<void> _start() async {
    final repo = ref.read(repoProvider);
    final ok = await runK(context, () async {
      await repo.startBubble(widget.circleId, _radius.round(), _hours);
      await repo.updateMe(settings: {'seenBubbleIntro': true});
    }, success: 'Bubble started');
    if (ok && mounted) {
      ref.invalidate(meProvider);
      ref.invalidate(circleDetailProvider(widget.circleId));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showIntro) {
      return KIntroPager(title: 'Bubbles', slides: _slides, doneLabel: 'Create a Bubble', onDone: () => setState(() => _showIntro = false));
    }
    final km = _radius / 1000;
    return KPage(
      title: 'Create a Bubble',
      largeTitle: false,
      leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.pop(), child: const Text('Cancel')),
      bottom: KButton('Start Bubble', icon: CupertinoIcons.circle_grid_hex_fill, onPressed: _start),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.md, KSpace.md, KSpace.lg),
          child: Column(children: [
            AnimatedContainer(
              duration: KMotion.fast,
              width: 120 + 120 * (_radius / 40000),
              height: 120 + 120 * (_radius / 40000),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: CupertinoColors.systemTeal.resolveFrom(context).withValues(alpha: 0.16),
                border: Border.all(color: CupertinoColors.systemTeal.resolveFrom(context).withValues(alpha: 0.6), width: 2),
              ),
              child: Icon(CupertinoIcons.person_fill, size: 36, color: CupertinoColors.systemTeal.resolveFrom(context)),
            ),
          ]),
        ),
        KSection(
          header: 'Size',
          footer: 'Your circle sees that you are somewhere inside this area.',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.sm, KSpace.md, KSpace.xs),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${km.toStringAsFixed(km < 10 ? 1 : 0)} km radius', style: KText.headline),
                CupertinoSlider(value: _radius, min: 500, max: 40000, divisions: 79, onChanged: (v) => setState(() => _radius = v)),
              ]),
            ),
          ],
        ),
        KSection(
          header: 'Ends after',
          footer: 'Your circle sees that you are in a Bubble. An SOS always shares your exact location.',
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.sm),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  groupValue: _hours,
                  onValueChanged: (v) => setState(() => _hours = v ?? 2),
                  children: {for (final h in [1, 2, 3, 4, 6]) h: Text('$h hr')},
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
