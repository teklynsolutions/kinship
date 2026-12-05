import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';

/// Driving details, opened from the Weekly Driver Report card on the Safety tab.
/// Phase 1 detects and shows when circle members are driving (speed on the map
/// and in the timeline). Drive reports, scores and crash detection
/// ship in Phase 2 (see docs/ROADMAP.md).
class DrivingTab extends ConsumerWidget {
  const DrivingTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final detection = me?.setting('driveDetection') ?? true;
    return KPage(
      title: 'Driving',
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: KSpace.md),
          child: _Hero(),
        ),
        const SizedBox(height: KSpace.lg),
        KSection(
          footer: 'Kinship uses speed from your phone to tell your circle when you are driving. Turning this off hides the "Driving" status, not your location.',
          children: [
            KSwitchRow(
              title: 'Drive Detection',
              icon: CupertinoIcons.car_fill,
              iconColor: CupertinoColors.systemBlue,
              value: detection,
              onChanged: (v) => runK(context, () async {
                await ref.read(repoProvider).updateMe(settings: {'driveDetection': v});
                ref.invalidate(meProvider);
              }),
            ),
          ],
        ),
        KSection(header: 'Coming next', children: [
          const KRow(icon: CupertinoIcons.chart_bar_alt_fill, iconColor: CupertinoColors.systemIndigo, title: 'Weekly Drive Reports', subtitle: 'Trips, top speed, hard braking and phone use', chevron: false),
          const KRow(icon: CupertinoIcons.exclamationmark_triangle_fill, iconColor: CupertinoColors.systemOrange, title: 'Crash Detection', subtitle: 'Automatic help alert after a serious crash', chevron: false),
          KRow(icon: CupertinoIcons.wrench_fill, iconColor: CupertinoColors.systemGrey, title: 'Roadside Assistance', subtitle: 'Towing, flat tires, lockouts', onTap: () => context.go('/membership')),
        ]),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();
  @override
  Widget build(BuildContext context) => KCard(
        padding: const EdgeInsets.all(KSpace.lg),
        child: Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: CupertinoColors.systemBlue.resolveFrom(context).withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(CupertinoIcons.car_detailed, color: CupertinoColors.systemBlue.resolveFrom(context), size: 28),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Safer drives, together', style: KText.headline),
              const SizedBox(height: 2),
              Text('See when your people are on the road and how fast they are going, live on the map.', style: KText.subhead.secondaryIn(context)),
            ]),
          ),
        ]),
      );
}
