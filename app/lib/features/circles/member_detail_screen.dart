import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';
import '../../ui/map_markers.dart';
import '../safety/checkin_sheet.dart';

class MemberDetailScreen extends ConsumerStatefulWidget {
  const MemberDetailScreen({super.key, required this.circleId, required this.userId});
  final String circleId;
  final String userId;
  @override
  ConsumerState<MemberDetailScreen> createState() => _MemberDetailScreenState();
}

class _MemberDetailScreenState extends ConsumerState<MemberDetailScreen> {
  GoogleMapController? _map;
  DateTime _day = DateTime.now();
  BitmapDescriptor? _icon;

  Member? _member(CircleDetail? c) => c?.members.where((m) => m.userId == widget.userId).firstOrNull;

  Future<void> _loadIcon(Member m) async {
    final icon = await MarkerFactory.avatar(initials: m.initials, color: m.avatarColor, dimmed: m.location.state != LocationState.live, devicePixelRatio: MediaQuery.devicePixelRatioOf(context));
    if (mounted) setState(() => _icon = icon);
  }

  Future<void> _directions(GeoPoint p) async {
    final uri = Platform.isIOS
        ? Uri.parse('https://maps.apple.com/?daddr=${p.lat},${p.lng}&dirflg=d')
        : Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _message() async {
    await runK(context, () async {
      final threadId = await ref.read(repoProvider).directThread(widget.circleId, widget.userId);
      if (mounted) context.push('/chat/${widget.circleId}/thread/$threadId');
    });
  }

  void _fit(List<HistoryPoint> pts, GeoPoint? current) {
    final all = [...pts.map((p) => LatLng(p.lat, p.lng)), if (current != null) LatLng(current.lat, current.lng)];
    if (_map == null || all.isEmpty) return;
    if (all.length == 1) {
      _map!.animateCamera(CameraUpdate.newLatLngZoom(all.first, 15));
      return;
    }
    final lats = all.map((l) => l.latitude), lngs = all.map((l) => l.longitude);
    _map!.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(southwest: LatLng(lats.reduce((a, b) => a < b ? a : b), lngs.reduce((a, b) => a < b ? a : b)), northeast: LatLng(lats.reduce((a, b) => a > b ? a : b), lngs.reduce((a, b) => a > b ? a : b))),
      60,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final circle = ref.watch(circleDetailProvider(widget.circleId)).value;
    final member = _member(circle);
    final me = ref.watch(meProvider).value;
    final imperial = me?.settings['units'] == 'imperial';
    final places = {for (final p in ref.watch(placesProvider(widget.circleId)).value ?? const <Place>[]) p.id: p};
    final history = ref.watch(historyProvider((circleId: widget.circleId, userId: widget.userId, day: _day)));

    if (member == null) {
      return const CupertinoPageScaffold(navigationBar: CupertinoNavigationBar(), child: KLoading());
    }
    if (_icon == null) _loadIcon(member);
    ref.listen(historyProvider((circleId: widget.circleId, userId: widget.userId, day: _day)), (_, next) {
      final h = next.value;
      if (h != null) _fit(h.points, member.location.mapPoint);
    });

    final current = member.location.mapPoint;
    final points = history.value?.points ?? const <HistoryPoint>[];
    final historyDays = circle?.entitlements.historyDays ?? 2;
    final isMe = member.userId == me?.id;

    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        middle: Text(member.firstName),
        previousPageTitle: circle?.name,
        backgroundColor: KColors.glass.resolveFrom(context),
        border: null,
      ),
      child: Column(children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.38,
          child: GoogleMap(
            initialCameraPosition: CameraPosition(target: current == null ? const LatLng(0, 0) : LatLng(current.lat, current.lng), zoom: current == null ? 2 : 15),
            style: MediaQuery.platformBrightnessOf(context) == Brightness.dark ? mapStyleDark : mapStyleLight,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            myLocationButtonEnabled: false,
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 44),
            onMapCreated: (c) {
              _map = c;
              _fit(points, current);
            },
            markers: {
              if (current != null && _icon != null) Marker(markerId: const MarkerId('me'), position: LatLng(current.lat, current.lng), icon: _icon!, anchor: const Offset(0.5, 1)),
            },
            circles: {
              if (member.location.state == LocationState.bubble && member.location.bubble != null)
                Circle(
                  circleId: const CircleId('bubble'),
                  center: LatLng(member.location.bubble!.lat, member.location.bubble!.lng),
                  radius: member.location.bubbleRadiusM ?? 1000,
                  fillColor: member.avatarColor.withValues(alpha: 0.15),
                  strokeColor: member.avatarColor,
                  strokeWidth: 2,
                ),
            },
            polylines: {
              if (points.length > 1)
                Polyline(
                  polylineId: const PolylineId('trail'),
                  points: points.map((p) => LatLng(p.lat, p.lng)).toList(),
                  color: KColors.brand.resolveFrom(context),
                  width: 4,
                  jointType: JointType.round,
                  startCap: Cap.roundCap,
                  endCap: Cap.roundCap,
                ),
            },
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: KSpace.huge), children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.md),
              child: Row(children: [
                KAvatar(initials: member.initials, color: member.avatarColor, size: 56),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(member.fullName, style: KText.title3),
                    Text(memberStatus(member, places, imperial: imperial), style: KText.subhead.secondaryIn(context)),
                  ]),
                ),
                if (member.location.battery != null) KBattery(level: member.location.battery!, charging: member.location.charging ?? false),
              ]),
            ),
            if (isMe)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                child: Row(children: [
                  Expanded(child: _Action(icon: CupertinoIcons.checkmark_seal_fill, label: 'Check In', onTap: () => showCheckInSheet(context, widget.circleId))),
                  const SizedBox(width: KSpace.xs),
                  Expanded(
                    child: member.location.state == LocationState.bubble
                        ? _Action(icon: CupertinoIcons.circle, label: 'Pop Bubble', onTap: () => runK(context, () => ref.read(repoProvider).popBubble(widget.circleId), success: 'Bubble popped'))
                        : _Action(icon: CupertinoIcons.circle_grid_hex_fill, label: 'Bubble', onTap: () => context.push('/bubble/${widget.circleId}')),
                  ),
                  const SizedBox(width: KSpace.xs),
                  Expanded(child: _Action(icon: CupertinoIcons.exclamationmark_shield_fill, label: 'SOS', onTap: () => context.push('/sos'))),
                ]),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                child: Row(children: [
                  Expanded(child: _Action(icon: CupertinoIcons.chat_bubble_fill, label: 'Message', onTap: _message)),
                  const SizedBox(width: KSpace.xs),
                  Expanded(child: _Action(icon: CupertinoIcons.car_fill, label: 'Directions', onTap: current == null ? null : () => _directions(current))),
                  const SizedBox(width: KSpace.xs),
                  Expanded(
                    child: _Action(
                      icon: CupertinoIcons.arrow_clockwise,
                      label: 'Refresh',
                      onTap: () => runK(context, () => ref.read(repoProvider).requestRefresh(widget.circleId, widget.userId), success: 'Asked ${member.firstName}\'s phone for an update'),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: KSpace.lg),
            _DayPicker(
              selected: _day,
              days: historyDays,
              onSelect: (d) => setState(() => _day = d),
            ),
            const SizedBox(height: KSpace.sm),
            history.when(
              loading: () => const Padding(padding: EdgeInsets.all(KSpace.xl), child: KLoading()),
              error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(historyProvider)),
              data: (h) => _Timeline(history: h, places: places, member: member, imperial: imperial),
            ),
            if (historyDays < 30)
              Padding(
                padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.md, KSpace.md, 0),
                child: KCard(
                  onTap: () => context.go('/membership'),
                  child: Row(children: [
                    Icon(CupertinoIcons.clock_fill, color: KColors.brand.resolveFrom(context)),
                    const SizedBox(width: KSpace.sm),
                    Expanded(child: Text('This circle keeps $historyDays days of history. Upgrade for up to 30 days.', style: KText.subhead)),
                    Icon(CupertinoIcons.chevron_right, size: 14, color: KColors.tertiaryLabel.resolveFrom(context)),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
          child: Column(children: [
            Icon(icon, color: KColors.brand.resolveFrom(context)),
            const SizedBox(height: 4),
            Text(label, style: KText.caption1.copyWith(color: KColors.brand.resolveFrom(context), fontWeight: FontWeight.w500)),
          ]),
        ),
      );
}

class _DayPicker extends StatelessWidget {
  const _DayPicker({required this.selected, required this.days, required this.onSelect});
  final DateTime selected;
  final int days;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final list = List.generate(days.clamp(1, 30), (i) => DateTime(today.year, today.month, today.day).subtract(Duration(days: i)));
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: KSpace.xs),
        itemBuilder: (c, i) {
          final d = list[i];
          final active = d.year == selected.year && d.month == selected.month && d.day == selected.day;
          return GestureDetector(
            onTap: () => onSelect(d),
            child: AnimatedContainer(
              duration: KMotion.fast,
              width: 52,
              decoration: BoxDecoration(color: active ? KColors.brand.resolveFrom(context) : KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(i == 0 ? 'Today' : DateFormat.E().format(d), style: KText.caption1.copyWith(color: active ? CupertinoColors.white : KColors.secondaryLabel.resolveFrom(context))),
                Text('${d.day}', style: KText.headline.copyWith(color: active ? CupertinoColors.white : null)),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.history, required this.places, required this.member, required this.imperial});
  final History history;
  final Map<String, Place> places;
  final Member member;
  final bool imperial;

  @override
  Widget build(BuildContext context) {
    if (history.paused) {
      return const KEmptyState(icon: CupertinoIcons.pause_circle_fill, title: 'Sharing paused', message: 'History is hidden while location sharing is paused.');
    }
    final events = history.events.reversed.toList();
    final distance = _distance(history.points);
    final drives = history.points.where((p) => p.activity == 'driving').length;
    return Column(children: [
      if (history.points.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: Row(children: [
            Expanded(child: _Stat(label: 'Distance', value: distanceText(distance, imperial: imperial))),
            const SizedBox(width: KSpace.xs),
            Expanded(child: _Stat(label: 'Places', value: '${events.where((e) => e.kind == 'arrived').length}')),
            const SizedBox(width: KSpace.xs),
            Expanded(child: _Stat(label: 'Moving', value: drives > 0 ? 'Drove' : 'On foot')),
          ]),
        ),
      const SizedBox(height: KSpace.md),
      if (events.isEmpty)
        const KEmptyState(icon: CupertinoIcons.time, title: 'No activity', message: 'Arrivals, departures and check-ins for this day will appear here.')
      else
        KSection(header: 'Timeline', children: [
          for (final e in events)
            KRow(
              icon: switch (e.kind) {
                'arrived' => CupertinoIcons.arrow_down_circle_fill,
                'left' => CupertinoIcons.arrow_up_circle_fill,
                'checkin' => CupertinoIcons.checkmark_seal_fill,
                'sos' => CupertinoIcons.exclamationmark_triangle_fill,
                _ => CupertinoIcons.circle_fill,
              },
              iconColor: switch (e.kind) {
                'arrived' => CupertinoColors.systemGreen.resolveFrom(context),
                'left' => CupertinoColors.systemOrange.resolveFrom(context),
                'sos' => CupertinoColors.systemRed.resolveFrom(context),
                _ => KColors.brand.resolveFrom(context),
              },
              title: switch (e.kind) {
                'arrived' => 'Arrived at ${e.placeName ?? 'a place'}',
                'left' => 'Left ${e.placeName ?? 'a place'}',
                'checkin' => 'Checked in',
                'sos' => 'Sent a help alert',
                _ => e.kind,
              },
              value: clock(e.at),
            ),
        ]),
    ]);
  }

  double _distance(List<HistoryPoint> pts) {
    var total = 0.0;
    for (var i = 1; i < pts.length; i++) {
      total += Geolocator.distanceBetween(pts[i - 1].lat, pts[i - 1].lng, pts[i].lat, pts[i].lng);
    }
    return total;
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => KCard(
        padding: const EdgeInsets.symmetric(vertical: KSpace.sm, horizontal: KSpace.sm),
        child: Column(children: [Text(value, style: KText.headline), Text(label, style: KText.caption1.secondaryIn(context))]),
      );
}
