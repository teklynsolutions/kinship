import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';

class ThreadListScreen extends ConsumerWidget {
  const ThreadListScreen({super.key, required this.circleId});
  final String circleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final threads = ref.watch(threadsProvider(circleId));
    final circle = ref.watch(circleDetailProvider(circleId)).value;
    final me = ref.watch(meProvider).value;
    final members = {for (final m in circle?.members ?? const <Member>[]) m.userId: m};

    return KPage(
      title: 'Messages',
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => _newDirect(context, ref, circle, me?.id),
        child: const Icon(CupertinoIcons.square_pencil),
      ),
      children: [
        threads.when(
          loading: () => const SizedBox(height: 240, child: KLoading()),
          error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(threadsProvider(circleId))),
          data: (list) => KSection(children: [
            for (final t in list)
              _ThreadRow(
                thread: t,
                title: t.isCircle ? circle?.name ?? 'Circle' : t.memberIds.where((id) => id != me?.id).map((id) => members[id]?.firstName ?? 'Former member').join(', '),
                avatar: t.isCircle ? null : members[t.memberIds.firstWhere((id) => id != me?.id, orElse: () => '')],
                senderName: t.lastSenderId == me?.id ? 'You' : members[t.lastSenderId]?.firstName,
                onTap: () => context.push('/chat/$circleId/thread/${t.id}'),
              ),
          ]),
        ),
      ],
    );
  }

  Future<void> _newDirect(BuildContext context, WidgetRef ref, CircleDetail? circle, String? myId) async {
    final others = (circle?.members ?? const <Member>[]).where((m) => m.userId != myId).toList();
    if (others.isEmpty) {
      await showKAlert(context, title: 'No one to message yet', message: 'Invite people to your circle first.');
      return;
    }
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (s) => CupertinoActionSheet(
        title: const Text('New message to'),
        actions: [
          for (final m in others)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(s);
                await runK(context, () async {
                  final id = await ref.read(repoProvider).directThread(circleId, m.userId);
                  if (context.mounted) context.push('/chat/$circleId/thread/$id');
                });
              },
              child: Text(m.fullName),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(s), child: const Text('Cancel')),
      ),
    );
  }
}

class _ThreadRow extends StatelessWidget {
  const _ThreadRow({required this.thread, required this.title, required this.avatar, required this.senderName, required this.onTap});
  final ChatThread thread;
  final String title;
  final Member? avatar;
  final String? senderName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = thread.lastMessage == null ? 'No messages yet' : '${senderName != null ? '$senderName: ' : ''}${thread.lastMessage}';
    return CupertinoListTile(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: 10),
      leadingSize: 44,
      leading: avatar != null
          ? KAvatar(initials: avatar!.initials, color: avatar!.avatarColor)
          : Container(
              decoration: BoxDecoration(color: KColors.brandSoft.resolveFrom(context), shape: BoxShape.circle),
              child: Icon(CupertinoIcons.person_3_fill, color: KColors.brand.resolveFrom(context)),
            ),
      title: Text(title, style: thread.unread > 0 ? KText.headline : KText.body),
      subtitle: Text(preview, style: KText.subhead.secondaryIn(context), maxLines: 2),
      additionalInfo: thread.lastMessageAt == null ? null : Text(timeAgo(thread.lastMessageAt!), style: KText.footnote.secondaryIn(context)),
      trailing: thread.unread > 0 ? KBadge(thread.unread) : const CupertinoListTileChevron(),
      onTap: onTap,
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.circleId, required this.threadId});
  final String circleId;
  final String threadId;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // List is reversed: reaching max extent means the oldest loaded message.
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) ref.read(chatProvider(widget.threadId).notifier).loadOlder();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    ref.invalidate(threadsProvider(widget.circleId));
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    final me = ref.read(meProvider).value;
    if (text.isEmpty || me == null) return;
    _input.clear();
    ref.read(chatProvider(widget.threadId).notifier).send(text, me.id);
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(chatProvider(widget.threadId));
    final me = ref.watch(meProvider).value;
    final circle = ref.watch(circleDetailProvider(widget.circleId)).value;
    final members = {for (final m in circle?.members ?? const <Member>[]) m.userId: m};
    final threads = ref.watch(threadsProvider(widget.circleId)).value;
    final thread = threads?.where((t) => t.id == widget.threadId).firstOrNull;
    final title = thread == null || thread.isCircle
        ? circle?.name ?? 'Chat'
        : thread.memberIds.where((id) => id != me?.id).map((id) => members[id]?.firstName ?? '').join(', ');

    return CupertinoPageScaffold(
      backgroundColor: KColors.surface.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(middle: Text(title), previousPageTitle: 'Messages', backgroundColor: KColors.glass.resolveFrom(context)),
      child: SafeArea(
        child: Column(children: [
          Expanded(
            child: messages.when(
              loading: () => const KLoading(),
              error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(chatProvider(widget.threadId))),
              data: (list) => list.isEmpty
                  ? const KEmptyState(icon: CupertinoIcons.chat_bubble_2, title: 'Say hello', message: 'Messages are private to this conversation and encrypted on our servers.')
                  : GestureDetector(
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: KSpace.sm, vertical: KSpace.sm),
                        itemCount: list.length,
                        itemBuilder: (c, i) {
                          final m = list[list.length - 1 - i];
                          final prev = i + 1 < list.length ? list[list.length - 2 - i] : null;
                          final mine = m.senderId == me?.id;
                          final showName = !mine && (thread?.isCircle ?? true) && prev?.senderId != m.senderId;
                          final showDate = prev == null || m.createdAt.difference(prev.createdAt).inMinutes > 30;
                          return Column(children: [
                            if (showDate)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
                                child: Text(DateFormat.MMMEd().add_jm().format(m.createdAt), style: KText.caption1.secondaryIn(context)),
                              ),
                            _Bubble(
                              message: m,
                              mine: mine,
                              name: showName ? members[m.senderId]?.firstName : null,
                              onRetry: () => ref.read(chatProvider(widget.threadId).notifier).retry(m),
                            ),
                          ]);
                        },
                      ),
                    ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(KSpace.sm, KSpace.xs, KSpace.xs, KSpace.xs),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: KColors.separator.resolveFrom(context), width: 0.5))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: CupertinoTextField(
                  controller: _input,
                  placeholder: 'Message',
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: KColors.background.resolveFrom(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: KColors.separator.resolveFrom(context), width: 0.5),
                  ),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.only(left: 6, bottom: 2),
                minimumSize: const Size(36, 36),
                onPressed: _send,
                child: Icon(CupertinoIcons.arrow_up_circle_fill, size: 34, color: KColors.brand.resolveFrom(context)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine, required this.name, required this.onRetry});
  final ChatMessage message;
  final bool mine;
  final String? name;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bg = mine ? KColors.brand.resolveFrom(context) : CupertinoColors.systemGrey5.resolveFrom(context);
    final fg = mine ? CupertinoColors.white : KColors.label.resolveFrom(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (name != null) Padding(padding: const EdgeInsets.only(left: 12, top: 6, bottom: 2), child: Text(name!, style: KText.caption1.secondaryIn(context))),
        Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
          if (message.state == SendState.failed)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 6),
              minimumSize: const Size(28, 28),
              onPressed: onRetry,
              child: Icon(CupertinoIcons.exclamationmark_circle_fill, color: CupertinoColors.systemRed.resolveFrom(context)),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
            child: Opacity(
              opacity: message.state == SendState.sending ? 0.6 : 1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
                child: Text(message.body, style: KText.body.copyWith(color: fg)),
              ),
            ),
          ),
        ]),
        if (message.state == SendState.failed)
          Padding(padding: const EdgeInsets.only(top: 2, right: 4), child: Text('Not delivered. Tap to retry.', style: KText.caption2.copyWith(color: CupertinoColors.systemRed.resolveFrom(context)))),
      ]),
    );
  }
}
