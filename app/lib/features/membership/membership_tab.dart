import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';

class _Plan {
  const _Plan(this.tier, this.name, this.price, this.color, this.features);
  final Tier tier;
  final String name;
  final String price;
  final Color color;
  final List<String> features;
}

const _plans = [
  _Plan(Tier.free, 'Free', 'Free', CupertinoColors.systemGrey, [
    'Live location sharing',
    '2 days of location history',
    '2 places with alerts',
    'SOS to circle and contacts',
    'Circle and private chat',
  ]),
  _Plan(Tier.plus, 'Plus', r'$4.99/mo', CupertinoColors.systemTeal, [
    'Everything in Free',
    '7 days of location history',
    'Unlimited place alerts',
    'Crash detection',
    'Identity theft protection',
  ]),
  _Plan(Tier.pro, 'Pro', r'$14.99/mo', Color(0xFFFFB800), [
    'Everything in Plus',
    '30 days of location history',
    'Weekly driver reports',
    '24/7 emergency dispatch',
    'Roadside assistance',
  ]),
  _Plan(Tier.premier, 'Premier', r'$24.99/mo', Color(0xFF5B4CF0), [
    'Everything in Pro',
    'Larger circles (up to 50)',
    'Higher reimbursement limits',
    'Priority support',
  ]),
];

/// Plans and what each includes. Prices are placeholders; purchasing goes
/// through StoreKit / Google Play Billing in Phase 3 (server already enforces tiers).
class MembershipTab extends ConsumerWidget {
  const MembershipTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = ref.watch(meProvider).value?.tier ?? Tier.free;
    return KPage(
      title: 'Membership',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: Text('Benefits apply to your whole circle when an admin is a member.', style: KText.subhead.secondaryIn(context)),
        ),
        const SizedBox(height: KSpace.md),
        for (final p in _plans)
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.md),
            child: _PlanCard(plan: p, current: p.tier == tier),
          ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.current});
  final _Plan plan;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final color = CupertinoDynamicColor.resolve(plan.color, context);
    return Container(
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: KColors.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(KRadius.lg),
        border: Border.all(color: current ? color : const Color(0x00000000), width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: KSpace.xs),
          Text(plan.name, style: KText.title3),
          const Spacer(),
          Text(plan.price, style: KText.headline.secondaryIn(context)),
        ]),
        const SizedBox(height: KSpace.sm),
        for (final f in plan.features)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Icon(CupertinoIcons.checkmark_alt, size: 18, color: color),
              const SizedBox(width: KSpace.xs),
              Expanded(child: Text(f, style: KText.subhead)),
            ]),
          ),
        const SizedBox(height: KSpace.md),
        if (current)
          const KButton('Current Plan', style: KButtonStyle.gray)
        else if (plan.tier != Tier.free)
          KButton(
            'Choose ${plan.name}',
            onPressed: () => showKAlert(context, title: 'Coming soon', message: 'In-app purchase arrives with the next release. Your plan will upgrade instantly when it does.'),
          ),
      ]),
    );
  }
}
