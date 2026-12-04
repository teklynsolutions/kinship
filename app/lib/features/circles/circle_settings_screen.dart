import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';

/// Circle management: name, members and roles, my sharing, Bubble, invite, leave.
class CircleSettingsScreen extends ConsumerWidget {
  const CircleSettingsScreen({super.key, required this.circleId});
  final String circleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circle = ref.watch(circleDetailProvider(circleId));
    final summary = (ref.watch(circlesProvider).value ?? const <CircleSummary>[]).where((c) => c.id == circleId).firstOrNull;
    final me = ref.watch(meProvider).value;
    final repo = ref.read(repoProvider);

    return circle.when(
      loading: () => const CupertinoPageScaffold(child: KLoading()),
      error: (e, _) => CupertinoPageScaffold(child: KErrorView(error: e, onRetry: () => ref.invalidate(circleDetailProvider(circleId)))),
      data: (c) {
        final mine = c.members.where((m) => m.userId == me?.id).firstOrNull;
        final inBubble = mine?.location.state == LocationState.bubble;
        return KPage(
          title: c.name,
          previousPageTitle: 'Settings',
          children: [
            KSection(header: 'Circle', children: [
              KRow(
                title: 'Name',
                value: c.name,
                icon: CupertinoIcons.textformat,
                onTap: c.isAdmin ? () => _rename(context, ref, c) : null,
                chevron: c.isAdmin,
              ),
              KRow(title: 'Invite Members', icon: CupertinoIcons.person_add_solid, iconColor: CupertinoColors.systemGreen, onTap: () => context.push('/circles/$circleId/invite')),
              KRow(title: 'Places', icon: CupertinoIcons.location_solid, iconColor: CupertinoColors.systemBlue, value: '${ref.watch(placesProvider(circleId)).value?.length ?? ''}', onTap: () {
                ref.read(selectedCircleProvider.notifier).select(circleId);
                context.go('/');
              }),
            ]),
            KSection(
              header: 'My location in this circle',
              footer: inBubble
                  ? 'Your Bubble ends ${_until(mine!.location.bubbleExpiresAt)}. The circle sees an approximate area only. It bursts automatically if you send an SOS.'
                  : 'A Bubble shows this circle only a rough area for a few hours instead of your exact location.',
              children: [
                KSwitchRow(
                  title: 'Share My Location',
                  icon: CupertinoIcons.location_fill,
                  iconColor: CupertinoColors.systemBlue,
                  value: summary?.sharingEnabled ?? true,
                  onChanged: (v) async {
                    if (!v && !await confirmK(context, title: 'Pause sharing?', message: 'Everyone in ${c.name} will be told that you paused location sharing.', action: 'Pause')) return;
                    if (context.mounted) {
                      await runK(context, () async {
                        await repo.setSharing(circleId, v);
                        ref.invalidate(circlesProvider);
                      });
                    }
                  },
                ),
                if (inBubble)
                  KRow(title: 'Pop Bubble', icon: CupertinoIcons.circle, iconColor: CupertinoColors.systemTeal, onTap: () => runK(context, () => repo.popBubble(circleId), success: 'Bubble popped'))
                else
                  KRow(title: 'Start a Bubble', icon: CupertinoIcons.circle_fill, iconColor: CupertinoColors.systemTeal, onTap: () => _bubble(context, ref)),
              ],
            ),
            KSection(header: 'Members', children: [
              for (final m in c.members)
                KRow(
                  leading: KAvatar(initials: m.initials, color: m.avatarColor, size: 40),
                  title: m.userId == me?.id ? '${m.fullName} (You)' : m.fullName,
                  subtitle: m.role == 'admin' ? 'Admin' : null,
                  onTap: c.isAdmin && m.userId != me?.id ? () => _memberActions(context, ref, c, m) : null,
                ),
            ]),
            KSection(children: [
              KRow(
                title: 'Leave Circle',
                destructive: true,
                chevron: false,
                onTap: () async {
                  if (await confirmK(context, title: 'Leave ${c.name}?', message: 'You will stop seeing this circle and they will stop seeing you.', action: 'Leave', destructive: true) && context.mounted) {
                    final ok = await runK(context, () => repo.leaveCircle(circleId));
                    if (ok && context.mounted) {
                      ref.invalidate(circlesProvider);
                      ref.read(selectedCircleProvider.notifier).select(null);
                      context.go('/');
                    }
                  }
                },
              ),
              if (c.isAdmin)
                KRow(
                  title: 'Delete Circle',
                  destructive: true,
                  chevron: false,
                  onTap: () async {
                    if (await confirmK(context, title: 'Delete ${c.name}?', message: 'This removes the circle, its places and its chat for everyone. This cannot be undone.', action: 'Delete', destructive: true) && context.mounted) {
                      final ok = await runK(context, () => repo.deleteCircle(circleId));
                      if (ok && context.mounted) {
                        ref.invalidate(circlesProvider);
                        ref.read(selectedCircleProvider.notifier).select(null);
                        context.go('/');
                      }
                    }
                  },
                ),
            ]),
          ],
        );
      },
    );
  }

  String _until(DateTime? t) => t == null ? 'soon' : 'at ${clock(t)}';

  Future<void> _rename(BuildContext context, WidgetRef ref, CircleDetail c) async {
    final controller = TextEditingController(text: c.name);
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (d) => CupertinoAlertDialog(
        title: const Text('Rename Circle'),
        content: Padding(padding: const EdgeInsets.only(top: KSpace.sm), child: CupertinoTextField(controller: controller, autofocus: true, maxLength: 40)),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(d, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty && context.mounted) {
      await runK(context, () async {
        await ref.read(repoProvider).renameCircle(circleId, name);
        ref.invalidate(circlesProvider);
        ref.invalidate(circleDetailProvider(circleId));
      });
    }
  }

  Future<void> _bubble(BuildContext context, WidgetRef ref) async {
    var radius = 2000.0;
    var hours = 2;
    final go = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Container(
          padding: EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, MediaQuery.paddingOf(c).bottom + KSpace.md),
          decoration: BoxDecoration(color: KColors.background.resolveFrom(c), borderRadius: const BorderRadius.vertical(top: Radius.circular(KRadius.xl))),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const KGrabber(),
            Text('Start a Bubble', style: KText.title2),
            const SizedBox(height: KSpace.xs),
            Text('Your circle will see that you are somewhere in this area, not exactly where.', style: KText.subhead.secondaryIn(context)),
            const SizedBox(height: KSpace.lg),
            Text('Area: ${(radius / 1000).toStringAsFixed(radius < 10000 ? 1 : 0)} km radius', style: KText.headline),
            CupertinoSlider(value: radius, min: 500, max: 40000, divisions: 79, onChanged: (v) => set(() => radius = v)),
            const SizedBox(height: KSpace.sm),
            Text('Duration', style: KText.headline),
            const SizedBox(height: KSpace.xs),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: hours,
                onValueChanged: (v) => set(() => hours = v ?? 2),
                children: {for (final h in [1, 2, 3, 4, 6]) h: Text('$h hr')},
              ),
            ),
            const SizedBox(height: KSpace.xl),
            KButton('Start Bubble', onPressed: () => Navigator.pop(c, true)),
          ]),
        ),
      ),
    );
    if (go == true && context.mounted) {
      await runK(context, () => ref.read(repoProvider).startBubble(circleId, radius.round(), hours), success: 'Bubble started');
    }
  }

  Future<void> _memberActions(BuildContext context, WidgetRef ref, CircleDetail c, Member m) async {
    final repo = ref.read(repoProvider);
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (s) => CupertinoActionSheet(
        title: Text(m.fullName),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(s);
              runK(context, () => repo.setRole(circleId, m.userId, m.role == 'admin' ? 'member' : 'admin'));
            },
            child: Text(m.role == 'admin' ? 'Remove Admin Rights' : 'Make Admin'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(s);
              if (await confirmK(context, title: 'Remove ${m.firstName}?', message: 'They will no longer see this circle.', action: 'Remove', destructive: true) && context.mounted) {
                await runK(context, () => repo.removeMember(circleId, m.userId));
              }
            },
            child: const Text('Remove from Circle'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(s), child: const Text('Cancel')),
      ),
    );
  }
}
