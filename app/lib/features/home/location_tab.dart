import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';
import '../../ui/map_markers.dart';
import '../../ui/patterns.dart';
import '../safety/checkin_sheet.dart';

/// The home screen: a full-bleed map of the active circle. A draggable People
/// sheet sits at the bottom; Check In, SOS and the map style float just above it.
/// Places open from the sheet header as their own list.
class LocationTab extends ConsumerStatefulWidget {
  const LocationTab({super.key});
  @override
  ConsumerState<LocationTab> createState() => _LocationTabState();
}

class _LocationTabState extends ConsumerState<LocationTab> {
  final _sheet = DraggableScrollableController();
  GoogleMapController? _map;
  Set<Marker> _markers = {};
  String? _fittedCircle;
  double _extent = 0.36;
  MapType _mapType = MapType.normal;

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  Future<void> _buildMarkers(CircleDetail circle, List<Place> places) async {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final markers = <Marker>{};
    final sos = ref.read(activeSosProvider).value ?? const [];
    for (final m in circle.members) {
      final p = m.location.mapPoint;
      if (p == null) continue;
      final icon = await MarkerFactory.avatar(
        initials: m.initials,
        color: m.avatarColor,
        dimmed: m.location.state != LocationState.live,
        alert: sos.any((a) => a.userId == m.userId),
        devicePixelRatio: dpr,
      );
      markers.add(Marker(
        markerId: MarkerId('m-${m.userId}'),
        position: LatLng(p.lat, p.lng),
        icon: icon,
        anchor: const Offset(0.5, 1),
        zIndexInt: 10,
        onTap: () => context.push('/member/${circle.id}/${m.userId}'),
      ));
    }
    if (mounted) setState(() => _markers = markers);
    if (_fittedCircle != circle.id) {
      _fittedCircle = circle.id;
      _fitTo(circle.members.map((m) => m.location.mapPoint).whereType<GeoPoint>().toList());
    }
  }

  void _fitTo(List<GeoPoint> pts) {
    final map = _map;
    if (map == null || pts.isEmpty) return;
    if (pts.length == 1) {
      map.animateCamera(CameraUpdate.newLatLngZoom(LatLng(pts.first.lat, pts.first.lng), 15));
      return;
    }
    var s = pts.first.lat, n = pts.first.lat, w = pts.first.lng, e = pts.first.lng;
    for (final p in pts) {
      s = p.lat < s ? p.lat : s;
      n = p.lat > n ? p.lat : n;
      w = p.lng < w ? p.lng : w;
      e = p.lng > e ? p.lng : e;
    }
    map.animateCamera(CameraUpdate.newLatLngBounds(LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e)), 80));
  }

  Future<void> _centerOnMe() async {
    final p = await ref.read(locationEngineProvider).refreshNow();
    if (p != null) await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lng), 16));
  }

  void _focusMember(Member m) {
    final p = m.location.mapPoint;
    if (p == null) return;
    _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lng), 16));
    _sheet.animateTo(0.22, duration: KMotion.normal, curve: KMotion.curve);
  }

  Future<void> _chooseMapType() async {
    final picked = await showCupertinoModalPopup<MapType>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: const Text('Map Style'),
        actions: [
          for (final (type, label) in const [(MapType.normal, 'Standard'), (MapType.hybrid, 'Satellite'), (MapType.terrain, 'Terrain')])
            CupertinoActionSheetAction(isDefaultAction: type == _mapType, onPressed: () => Navigator.pop(c, type), child: Text(label)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
      ),
    );
    if (picked != null && mounted) setState(() => _mapType = picked);
  }

  @override
  Widget build(BuildContext context) {
    final circleId = ref.watch(activeCircleIdProvider);
    final circlesAsync = ref.watch(circlesProvider);

    if (circlesAsync.isLoading && circleId == null) return const CupertinoPageScaffold(child: KLoading());
    if (circleId == null) {
      return CupertinoPageScaffold(
        backgroundColor: KColors.background.resolveFrom(context),
        child: KEmptyState(
          icon: CupertinoIcons.person_3_fill,
          title: 'No circle yet',
          message: 'Create a circle or join one with an invite code to start sharing.',
          action: KButton('Set Up a Circle', expand: false, onPressed: () => context.push('/circles/setup')),
        ),
      );
    }

    final circle = ref.watch(circleDetailProvider(circleId));
    final places = ref.watch(placesProvider(circleId)).value ?? const <Place>[];
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;

    ref.listen(circleDetailProvider(circleId), (_, next) {
      final c = next.value;
      if (c != null) unawaited(_buildMarkers(c, places));
    });
    ref.listen(activeSosProvider, (_, _) {
      final c = ref.read(circleDetailProvider(circleId)).value;
      if (c != null) unawaited(_buildMarkers(c, places));
    });

    final circles = <Circle>{
      for (final p in places)
        Circle(
          circleId: CircleId('p-${p.id}'),
          center: LatLng(p.lat, p.lng),
          radius: p.radiusM.toDouble(),
          strokeWidth: 1,
          strokeColor: KColors.brand.resolveFrom(context).withValues(alpha: 0.6),
          fillColor: KColors.brand.resolveFrom(context).withValues(alpha: 0.10),
        ),
      for (final m in circle.value?.members ?? const <Member>[])
        if (m.location.state == LocationState.bubble && m.location.bubble != null)
          Circle(
            circleId: CircleId('b-${m.userId}'),
            center: LatLng(m.location.bubble!.lat, m.location.bubble!.lng),
            radius: m.location.bubbleRadiusM ?? 1000,
            strokeWidth: 2,
            strokeColor: m.avatarColor.withValues(alpha: 0.7),
            fillColor: m.avatarColor.withValues(alpha: 0.15),
          ),
    };

    return CupertinoPageScaffold(
      child: LayoutBuilder(builder: (context, box) => Stack(children: [
        Positioned.fill(
          child: GoogleMap(
            initialCameraPosition: const CameraPosition(target: LatLng(37.7749, -122.4194), zoom: 3),
            style: _mapType == MapType.normal ? (dark ? mapStyleDark : mapStyleLight) : null,
            mapType: _mapType,
            markers: _markers,
            circles: circles,
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            padding: EdgeInsets.only(bottom: MediaQuery.sizeOf(context).height * 0.22, top: 100),
            onMapCreated: (c) {
              _map = c;
              final detail = circle.value;
              if (detail != null) {
                _fittedCircle = null;
                unawaited(_buildMarkers(detail, places));
              }
            },
          ),
        ),
        _TopBar(circleId: circleId, circleName: circle.value?.name ?? '…'),
        Positioned(
          right: KSpace.md,
          top: MediaQuery.paddingOf(context).top + 64,
          child: Column(children: [
            KCircleButton(icon: CupertinoIcons.location_fill, semanticLabel: 'Center on me', onPressed: _centerOnMe),
            const SizedBox(height: KSpace.xs),
            KCircleButton(
              icon: CupertinoIcons.person_3_fill,
              semanticLabel: 'Show everyone',
              onPressed: () => _fitTo((circle.value?.members ?? const <Member>[]).map((m) => m.location.mapPoint).whereType<GeoPoint>().toList()),
            ),
          ]),
        ),
        // Quick actions ride just above the sheet and fade out when it is expanded.
        Positioned(
          left: KSpace.md,
          right: KSpace.md,
          bottom: box.maxHeight * _extent + KSpace.xs,
          child: IgnorePointer(
            ignoring: _extent > 0.6,
            child: AnimatedOpacity(
              duration: KMotion.fast,
              opacity: _extent > 0.6 ? 0 : 1,
              child: Row(children: [
                KFloatingPill(label: 'Check In', icon: CupertinoIcons.checkmark_seal_fill, onPressed: () => showCheckInSheet(context, circleId)),
                const SizedBox(width: KSpace.xs),
                KFloatingPill(label: 'SOS', icon: CupertinoIcons.exclamationmark_shield_fill, color: CupertinoColors.systemRed, onPressed: () => context.push('/sos')),
                const Spacer(),
                KCircleButton(icon: CupertinoIcons.map_fill, semanticLabel: 'Map style', onPressed: _chooseMapType),
              ]),
            ),
          ),
        ),
        NotificationListener<DraggableScrollableNotification>(
          onNotification: (n) {
            if ((n.extent - _extent).abs() > 0.005) setState(() => _extent = n.extent);
            return false;
          },
          child: DraggableScrollableSheet(
          controller: _sheet,
          initialChildSize: 0.36,
          minChildSize: 0.14,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.14, 0.36, 0.92],
          builder: (context, scroll) => _Sheet(
            scroll: scroll,
            circleId: circleId,
            circle: circle,
            places: places,
            onFocusMember: _focusMember,
          ),
        ),
        ),
      ])),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.circleId, required this.circleName});
  final String circleId;
  final String circleName;

  Future<void> _switchCircle(BuildContext context, WidgetRef ref) async {
    final circles = ref.read(circlesProvider).value ?? const [];
    HapticFeedback.selectionClick();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: const Text('Circles'),
        actions: [
          for (final circle in circles)
            CupertinoActionSheetAction(
              isDefaultAction: circle.id == circleId,
              onPressed: () {
                ref.read(selectedCircleProvider.notifier).select(circle.id);
                Navigator.pop(c);
              },
              child: Text('${circle.name}  ·  ${circle.memberCount}'),
            ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(c);
              context.push('/circles/create');
            },
            child: const Text('Create a Circle'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(c);
              context.push('/circles/join');
            },
            child: const Text('Join a Circle'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider(circleId));
    final sos = (ref.watch(activeSosProvider).value ?? const <SosAlert>[]).where((a) => !a.mine).toList();
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.xs, KSpace.md, 0),
          child: Column(children: [
            Row(children: [
              KCircleButton(icon: CupertinoIcons.gear_alt_fill, semanticLabel: 'Settings', onPressed: () => context.push('/settings')),
              const Spacer(),
              Semantics(
                button: true,
                label: 'Current circle $circleName. Switch circle',
                child: GestureDetector(
                  onTap: () => _switchCircle(context, ref),
                  child: KGlass(
                    radius: KRadius.pill,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: Text(circleName, style: KText.headline, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 6),
                      Icon(CupertinoIcons.chevron_down, size: 13, color: KColors.secondaryLabel.resolveFrom(context)),
                    ]),
                  ),
                ),
              ),
              const Spacer(),
              KCircleButton(icon: CupertinoIcons.chat_bubble_2_fill, semanticLabel: 'Messages', badge: unread, onPressed: () => context.push('/chat/$circleId')),
            ]),
            for (final a in sos)
              Padding(
                padding: const EdgeInsets.only(top: KSpace.xs),
                child: GestureDetector(
                  onTap: () => context.push('/member/$circleId/${a.userId}'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(color: CupertinoColors.systemRed.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.lg)),
                    child: Row(children: [
                      const Icon(CupertinoIcons.exclamationmark_triangle_fill, color: CupertinoColors.white),
                      const SizedBox(width: KSpace.sm),
                      Expanded(
                        child: Text(
                          a.trigger == 'crash' ? '${a.firstName} may have been in a crash' : '${a.firstName} sent a help alert',
                          style: KText.headline.copyWith(color: CupertinoColors.white),
                        ),
                      ),
                      const Icon(CupertinoIcons.chevron_right, color: CupertinoColors.white, size: 16),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Sheet extends ConsumerWidget {
  const _Sheet({required this.scroll, required this.circleId, required this.circle, required this.places, required this.onFocusMember});
  final ScrollController scroll;
  final String circleId;
  final AsyncValue<CircleDetail> circle;
  final List<Place> places;
  final ValueChanged<Member> onFocusMember;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final imperial = me?.settings['units'] == 'imperial';
    final placeMap = {for (final p in places) p.id: p};
    return Container(
      decoration: BoxDecoration(
        color: KColors.background.resolveFrom(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(KRadius.xl)),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 20, offset: Offset(0, -2))],
      ),
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.sm),
              child: Column(children: [
                const KGrabber(),
                Row(children: [
                  Expanded(child: Text('People', style: KText.title2)),
                  KButton(
                    'Places',
                    small: true,
                    expand: false,
                    style: KButtonStyle.tinted,
                    icon: CupertinoIcons.building_2_fill,
                    onPressed: () => context.push('/places/$circleId'),
                  ),
                ]),
              ]),
            ),
          ),
          ...switch (circle) {
              AsyncData(:final value) => [
                  SliverList.builder(
                    itemCount: value.members.length,
                    itemBuilder: (c, i) => _MemberRow(
                      member: value.members[i],
                      isMe: value.members[i].userId == me?.id,
                      status: memberStatus(value.members[i], placeMap, imperial: imperial),
                      onTap: () => context.push('/member/$circleId/${value.members[i].userId}'),
                      onLongPress: () => onFocusMember(value.members[i]),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _AddRow(icon: CupertinoIcons.person_add_solid, label: 'Add a New Member', onTap: () => context.push('/circles/$circleId/invite')),
                  ),
                ],
              AsyncError(:final error) => [SliverToBoxAdapter(child: KErrorView(error: error, onRetry: () => ref.invalidate(circleDetailProvider(circleId))))],
              _ => [const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(KSpace.xl), child: KLoading()))],
            },
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.isMe, required this.status, required this.onTap, required this.onLongPress});
  final Member member;
  final bool isMe;
  final String status;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l = member.location;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Semantics(
        button: true,
        label: '${member.fullName}${isMe ? ', you' : ''}. $status',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: 10),
          child: Row(children: [
            SizedBox(
              width: 56,
              child: Column(children: [
                KAvatar(initials: member.initials, color: member.avatarColor, size: 48),
                if (l.battery != null) ...[const SizedBox(height: 3), KBattery(level: l.battery!, charging: l.charging ?? false)],
              ]),
            ),
            const SizedBox(width: KSpace.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(isMe ? '${member.firstName} (You)' : member.fullName, style: KText.headline, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                if (l.state == LocationState.live && l.placeId == null && l.point != null && !l.isDriving)
                  FutureBuilder<String?>(
                    future: addressFor(l.point!.lat, l.point!.lng),
                    builder: (c, s) => Text(s.data == null ? status : 'Near ${s.data} · ${timeAgo(l.recordedAt!).toLowerCase()}', style: KText.subhead.secondaryIn(context), maxLines: 1, overflow: TextOverflow.ellipsis),
                  )
                else
                  Text(status, style: KText.subhead.secondaryIn(context), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Icon(CupertinoIcons.chevron_right, size: 14, color: KColors.tertiaryLabel.resolveFrom(context)),
          ]),
        ),
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: 10),
        onPressed: onTap,
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: KColors.brandSoft.resolveFrom(context), shape: BoxShape.circle),
            child: Icon(icon, color: KColors.brand.resolveFrom(context)),
          ),
          const SizedBox(width: KSpace.sm),
          Text(label, style: KText.headline.copyWith(color: KColors.brand.resolveFrom(context))),
        ]),
      );
}
