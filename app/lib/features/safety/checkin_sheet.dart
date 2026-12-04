import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';

/// "Check in": tell the circle "I'm here" with your exact location and an optional note.
Future<void> showCheckInSheet(BuildContext context, String circleId) {
  return showCupertinoSheet<void>(context: context, showDragHandle: true, scrollableBuilder: (c, _) => _CheckInSheet(circleId: circleId));
}

class _CheckInSheet extends ConsumerStatefulWidget {
  const _CheckInSheet({required this.circleId});
  final String circleId;
  @override
  ConsumerState<_CheckInSheet> createState() => _CheckInSheetState();
}

class _CheckInSheetState extends ConsumerState<_CheckInSheet> {
  final _message = TextEditingController();
  String? _address;
  bool _locating = true;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    final p = await ref.read(locationEngineProvider).refreshNow();
    final a = p == null ? null : await addressFor(p.lat, p.lng);
    if (!mounted) return;
    setState(() {
      _address = a;
      _locating = false;
    });
  }

  Future<void> _send() async {
    final p = await ref.read(locationEngineProvider).refreshNow();
    if (p == null) {
      if (mounted) await showKAlert(context, title: 'Location unavailable', message: 'We could not get your location. Check that location access is on.');
      return;
    }
    if (!mounted) return;
    final ok = await runK(context, () => ref.read(repoProvider).checkIn(widget.circleId, p, placeName: _address, message: _message.text.trim()));
    if (ok && mounted) {
      Navigator.pop(context);
      showKToast(context, 'Checked in');
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Check In'),
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        border: null,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.md),
          child: Column(children: [
            KCard(
              child: Row(children: [
                Icon(CupertinoIcons.location_fill, color: KColors.brand.resolveFrom(context)),
                const SizedBox(width: KSpace.sm),
                Expanded(child: _locating ? const Align(alignment: Alignment.centerLeft, child: CupertinoActivityIndicator()) : Text(_address ?? 'Your current location', style: KText.body)),
              ]),
            ),
            const SizedBox(height: KSpace.sm),
            KTextField(controller: _message, placeholder: 'Add a note (optional)', maxLength: 200, capitalization: TextCapitalization.sentences),
            const SizedBox(height: KSpace.xs),
            Text('Everyone in this circle will get a notification with your location.', style: KText.footnote.secondaryIn(context)),
            const Spacer(),
            KButton('Check In', icon: CupertinoIcons.checkmark_seal_fill, onPressed: _send),
          ]),
        ),
      ),
    );
  }
}
