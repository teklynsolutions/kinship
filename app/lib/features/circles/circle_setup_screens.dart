import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';

class CircleSetupScreen extends StatelessWidget {
  const CircleSetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Spacer(),
            Text('Set up your circle', style: KText.title1, textAlign: TextAlign.center),
            const SizedBox(height: KSpace.sm),
            Text('A circle is a private group, like your family or close friends. Everyone in it can see each other on the map.', style: KText.body.secondaryIn(context), textAlign: TextAlign.center),
            const SizedBox(height: KSpace.xxl),
            _Choice(
              icon: CupertinoIcons.person_3_fill,
              title: 'Create a new circle',
              text: 'Start one and invite your people with a code.',
              onTap: () => context.push('/circles/create'),
            ),
            const SizedBox(height: KSpace.sm),
            _Choice(
              icon: CupertinoIcons.ticket_fill,
              title: 'Join with an invite code',
              text: 'Someone already sent you a 6-character code.',
              onTap: () => context.push('/circles/join'),
            ),
            const Spacer(flex: 2),
          ]),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KCard(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: KColors.brandSoft.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
            child: Icon(icon, color: KColors.brand.resolveFrom(context)),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: KText.headline), Text(text, style: KText.subhead.secondaryIn(context))])),
          Icon(CupertinoIcons.chevron_right, size: 16, color: KColors.tertiaryLabel.resolveFrom(context)),
        ]),
      );
}

class CreateCircleScreen extends ConsumerStatefulWidget {
  const CreateCircleScreen({super.key});
  @override
  ConsumerState<CreateCircleScreen> createState() => _CreateCircleScreenState();
}

class _CreateCircleScreenState extends ConsumerState<CreateCircleScreen> {
  final _name = TextEditingController();

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    await runK(context, () async {
      final created = await ref.read(repoProvider).createCircle(name);
      ref.invalidate(circlesProvider);
      ref.read(selectedCircleProvider.notifier).select(created.id);
      ref.read(realtimeProvider).resubscribe();
      if (mounted) context.go('/circles/${created.id}/invite?new=1');
    });
  }

  @override
  Widget build(BuildContext context) {
    return KPage(
      title: 'New Circle',
      bottom: KButton('Create Circle', onPressed: _create),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Give it a name your people will recognize.', style: KText.subhead.secondaryIn(context)),
            const SizedBox(height: KSpace.md),
            KTextField(controller: _name, placeholder: 'e.g. Family, Roommates', autofocus: true, capitalization: TextCapitalization.words, maxLength: 40, onSubmitted: (_) => _create()),
            const SizedBox(height: KSpace.md),
            Wrap(spacing: KSpace.xs, runSpacing: KSpace.xs, children: [
              for (final s in ['Family', 'Friends', 'Partner', 'Roommates', 'Team'])
                KButton(s, small: true, expand: false, style: KButtonStyle.gray, onPressed: () => _name.text = s),
            ]),
          ]),
        ),
      ],
    );
  }
}

class JoinCircleScreen extends ConsumerStatefulWidget {
  const JoinCircleScreen({super.key});
  @override
  ConsumerState<JoinCircleScreen> createState() => _JoinCircleScreenState();
}

class _JoinCircleScreenState extends ConsumerState<JoinCircleScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  Future<void> _join(String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runK(context, () async {
      final id = await ref.read(repoProvider).joinCircle(code);
      ref.invalidate(circlesProvider);
      ref.read(selectedCircleProvider.notifier).select(id);
      ref.read(realtimeProvider).resubscribe();
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      HapticFeedback.mediumImpact();
      showKToast(context, 'You joined the circle');
      context.go('/');
    } else {
      _code.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return KPage(
      title: 'Join a Circle',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: Column(children: [
            Text('Enter the 6-character invite code.', style: KText.subhead.secondaryIn(context)),
            const SizedBox(height: KSpace.lg),
            KCodeInput(controller: _code, alphanumeric: true, onCompleted: _join),
            if (_busy) const Padding(padding: EdgeInsets.only(top: KSpace.lg), child: KLoading()),
          ]),
        ),
      ],
    );
  }
}

final _inviteProvider = FutureProvider.family<Invite, String>((ref, id) => ref.watch(repoProvider).invite(id));

class InviteScreen extends ConsumerWidget {
  const InviteScreen({super.key, required this.circleId, this.isNew = false});
  final String circleId;
  final bool isNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = ref.watch(_inviteProvider(circleId));
    final circle = ref.watch(circleDetailProvider(circleId)).value;
    return KPage(
      title: isNew ? 'Invite your people' : 'Invite Members',
      trailing: isNew ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.go('/'), child: const Text('Done')) : null,
      children: [
        invite.when(
          loading: () => const SizedBox(height: 200, child: KLoading()),
          error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(_inviteProvider(circleId))),
          data: (inv) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
            child: Column(children: [
              Text('Share this code with people you want in ${circle?.name ?? 'your circle'}.', style: KText.body.secondaryIn(context), textAlign: TextAlign.center),
              const SizedBox(height: KSpace.xl),
              KCard(
                padding: const EdgeInsets.symmetric(vertical: KSpace.xl),
                child: Column(children: [
                  Semantics(
                    label: 'Invite code ${inv.code.split('').join(' ')}',
                    child: ExcludeSemantics(
                      child: Text(inv.code.split('').join(' '), style: KText.largeTitle.copyWith(letterSpacing: 4, color: KColors.brand.resolveFrom(context))),
                    ),
                  ),
                  const SizedBox(height: KSpace.xs),
                  Text('Expires ${DateFormat.MMMd().add_jm().format(inv.expiresAt)}', style: KText.footnote.secondaryIn(context)),
                ]),
              ),
              const SizedBox(height: KSpace.lg),
              KButton('Share Code', icon: CupertinoIcons.share, onPressed: () => SharePlus.instance.share(ShareParams(
                    text: 'Join my circle "${circle?.name ?? ''}" on Kinship. Open the app and enter code ${inv.code}. It expires in 3 days.',
                  ))),
              const SizedBox(height: KSpace.sm),
              KButton('Copy Code', style: KButtonStyle.tinted, icon: CupertinoIcons.doc_on_doc, onPressed: () {
                Clipboard.setData(ClipboardData(text: inv.code));
                showKToast(context, 'Code copied');
              }),
              if (circle?.isAdmin ?? false) ...[
                const SizedBox(height: KSpace.sm),
                KButton('Make a New Code', style: KButtonStyle.plain, onPressed: () async {
                  if (await confirmK(context, title: 'Make a new code?', message: 'The current code will stop working.', action: 'New Code') && context.mounted) {
                    await runK(context, () async {
                      await ref.read(repoProvider).newInvite(circleId);
                      ref.invalidate(_inviteProvider(circleId));
                    });
                  }
                }),
              ],
              const SizedBox(height: KSpace.lg),
              Text('Codes work for 3 days. Only share them with people you trust: anyone with the code can join and see the circle.', style: KText.footnote.secondaryIn(context), textAlign: TextAlign.center),
            ]),
          ),
        ),
      ],
    );
  }
}
