import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/patterns.dart';

class _Benefit {
  const _Benefit(this.icon, this.color, this.title, this.body);
  final IconData icon;
  final Color color;
  final String title;
  final String body;
}

class _Plan {
  const _Plan(this.tier, this.name, this.price, this.color, this.tagline, this.benefits);
  final Tier tier;
  final String name;
  final String price;
  final Color color;
  final String tagline;

  /// What this plan adds on top of the one below it.
  final List<_Benefit> benefits;
}

const _plans = [
  _Plan(Tier.free, 'Free', 'Free', CupertinoColors.systemGrey, 'The essentials for staying connected', [
    _Benefit(CupertinoIcons.location_fill, CupertinoColors.systemBlue, 'Live location sharing', 'Everyone in your circle on one map, in real time.'),
    _Benefit(CupertinoIcons.clock_fill, CupertinoColors.systemIndigo, '2 days of location history', 'See where your circle has been today and yesterday.'),
    _Benefit(CupertinoIcons.bell_fill, CupertinoColors.systemOrange, '2 places with alerts', 'Know when someone arrives at or leaves a place.'),
    _Benefit(CupertinoIcons.exclamationmark_shield_fill, CupertinoColors.systemRed, 'SOS help alerts', 'Alert your circle and emergency contacts with your location.'),
    _Benefit(CupertinoIcons.chat_bubble_2_fill, CupertinoColors.systemGreen, 'Circle and private chat', 'Message everyone, or one person, right from the map.'),
  ]),
  _Plan(Tier.plus, 'Plus', r'$4.99/mo', CupertinoColors.systemTeal, 'More history and peace of mind', [
    _Benefit(CupertinoIcons.clock_fill, CupertinoColors.systemIndigo, '7 days of location history', 'Look back over the past week of trips and places.'),
    _Benefit(CupertinoIcons.bell_fill, CupertinoColors.systemOrange, 'Unlimited place alerts', 'Alerts for every place your family goes.'),
    _Benefit(CupertinoIcons.car_detailed, CupertinoColors.systemOrange, 'Crash detection', 'Help is alerted automatically after a serious crash.'),
    _Benefit(CupertinoIcons.lock_shield_fill, CupertinoColors.systemIndigo, 'Identity theft protection', 'Breach alerts and help if your identity is stolen.'),
  ]),
  _Plan(Tier.pro, 'Pro', r'$14.99/mo', Color(0xFFFFB800), 'Protection on the road', [
    _Benefit(CupertinoIcons.clock_fill, CupertinoColors.systemIndigo, '30 days of location history', 'A full month of trips, drives and places.'),
    _Benefit(CupertinoIcons.chart_bar_alt_fill, CupertinoColors.systemBlue, 'Weekly driver reports', 'Top speed, hard braking and phone use for each driver.'),
    _Benefit(CupertinoIcons.phone_fill, CupertinoColors.systemRed, '24/7 emergency dispatch', 'Trained agents send help to your location.'),
    _Benefit(CupertinoIcons.wrench_fill, CupertinoColors.systemGrey, 'Roadside assistance', 'Towing, flat tires and lockouts.'),
  ]),
  _Plan(Tier.premier, 'Premier', r'$24.99/mo', Color(0xFF5B4CF0), 'The most for bigger families', [
    _Benefit(CupertinoIcons.person_3_fill, CupertinoColors.systemPurple, 'Larger circles', 'Up to 50 people in a circle.'),
    _Benefit(CupertinoIcons.shield_lefthalf_fill, CupertinoColors.systemGreen, 'Higher reimbursement limits', 'More coverage for identity theft recovery.'),
    _Benefit(CupertinoIcons.headphones, CupertinoColors.systemPink, 'Priority support', 'Answers within 24 hours, in the app or by email.'),
  ]),
];

/// Membership: a hero card for the current plan, what it includes, then what
/// each upgrade adds. Prices are placeholders; purchasing goes through
/// StoreKit / Google Play Billing in Phase 3 (the server already enforces tiers).
class MembershipTab extends ConsumerWidget {
  const MembershipTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final tier = me?.tier ?? Tier.free;
    final found = _plans.indexWhere((p) => p.tier == tier);
    final index = found < 0 ? 0 : found;
    final current = _plans[index];
    final included = [for (final p in _plans.take(index + 1)) ...p.benefits];
    final upgrades = _plans.skip(index + 1).toList();

    return KPage(
      title: 'Membership',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: _Hero(name: me?.firstName, plan: current),
        ),
        KSectionTitle('Included in ${current.name}'),
        KDashCard(children: [
          for (final b in included) KDashRow(icon: b.icon, iconColor: b.color, title: b.title, subtitle: b.body),
        ]),
        for (final p in upgrades) ...[
          KSectionTitle('Add with ${p.name}', trailing: Text(p.price, style: KText.headline.secondaryIn(context))),
          KDashCard(children: [
            for (final b in p.benefits) KDashRow(icon: b.icon, iconColor: b.color, title: b.title, subtitle: b.body),
            Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.xs, KSpace.md, KSpace.md),
              child: KButton(
                'Choose ${p.name}',
                onPressed: () => showKAlert(context, title: 'Coming soon', message: 'In-app purchase arrives with the next release. Your plan will upgrade instantly when it does.'),
              ),
            ),
          ]),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.lg, KSpace.lg, 0),
          child: Text('Benefits apply to your whole circle when an admin is a member.', style: KText.footnote.secondaryIn(context), textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.name, required this.plan});
  final String? name;
  final _Plan plan;

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    final deep = Color.lerp(brand, const Color(0xFF000000), 0.25)!;
    final accent = CupertinoDynamicColor.resolve(plan.color, context);
    return Container(
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [brand, deep], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(KRadius.xl),
        boxShadow: [BoxShadow(color: brand.withValues(alpha: 0.30), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Stack(children: [
        // Kinship's mark: two overlapping rings, a circle of people.
        Positioned(
          right: -24,
          top: -24,
          child: SizedBox(
            width: 140,
            height: 110,
            child: Stack(children: [
              _Ring(left: 0, color: CupertinoColors.white.withValues(alpha: 0.12)),
              _Ring(left: 40, color: CupertinoColors.white.withValues(alpha: 0.12)),
            ]),
          ),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name == null ? 'Your membership' : 'Hi $name', style: KText.title2.copyWith(color: CupertinoColors.white)),
          const SizedBox(height: 2),
          Text('You and your circle are on', style: KText.subhead.copyWith(color: CupertinoColors.white.withValues(alpha: 0.85))),
          const SizedBox(height: KSpace.md),
          Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: accent, shape: BoxShape.circle, border: Border.all(color: CupertinoColors.white, width: 1.5))),
            const SizedBox(width: KSpace.xs),
            Text('Kinship ${plan.name}', style: KText.title1.copyWith(color: CupertinoColors.white)),
          ]),
          const SizedBox(height: 2),
          Text(plan.tagline, style: KText.subhead.copyWith(color: CupertinoColors.white.withValues(alpha: 0.85))),
        ]),
      ]),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.left, required this.color});
  final double left;
  final Color color;
  @override
  Widget build(BuildContext context) => Positioned(
        left: left,
        top: 0,
        child: Container(width: 100, height: 100, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 14))),
      );
}
