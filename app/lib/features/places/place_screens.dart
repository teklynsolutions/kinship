import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/net/api.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';
import '../../ui/map_markers.dart';
import 'place_icons.dart';

// ------------------------------------------------------------------ detail + alerts

class PlaceDetailScreen extends ConsumerStatefulWidget {
  const PlaceDetailScreen({super.key, required this.circleId, required this.placeId});
  final String circleId;
  final String placeId;
  @override
  ConsumerState<PlaceDetailScreen> createState() => _PlaceDetailScreenState();
}

class _PlaceDetailScreenState extends ConsumerState<PlaceDetailScreen> {
  Map<String, PlaceAlert>? _alerts;

  Future<void> _save(Map<String, PlaceAlert> alerts) async {
    final previous = _alerts;
    setState(() => _alerts = alerts);
    try {
      await ref.read(repoProvider).setPlaceAlerts(widget.circleId, widget.placeId, alerts.values.where((a) => a.onArrive || a.onLeave).toList());
      ref.invalidate(placesProvider(widget.circleId));
    } on ApiException catch (e) {
      setState(() => _alerts = previous);
      if (!mounted) return;
      if (e.needsUpgrade) {
        if (await confirmK(context, title: 'More alerts with an upgrade', message: 'Your plan includes alerts for a limited number of places.', action: 'See Plans') && mounted) context.go('/membership');
      } else {
        await showKAlert(context, title: 'Could not save', message: e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(placesProvider(widget.circleId));
    final circle = ref.watch(circleDetailProvider(widget.circleId)).value;
    final me = ref.watch(meProvider).value;
    final place = places.value?.where((p) => p.id == widget.placeId).firstOrNull;
    if (place == null) {
      return CupertinoPageScaffold(navigationBar: const CupertinoNavigationBar(), child: places.isLoading ? const KLoading() : const KEmptyState(icon: CupertinoIcons.location_slash, title: 'Place removed', message: 'This place no longer exists.'));
    }
    final alerts = _alerts ??= {for (final a in place.myAlerts) a.subjectId: a};
    final others = (circle?.members ?? const <Member>[]).where((m) => m.userId != me?.id).toList();

    return KPage(
      title: place.name,
      previousPageTitle: 'Places',
      trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.push('/places/${widget.circleId}/${place.id}/edit'), child: const Text('Edit')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.lg),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(KRadius.md),
            child: SizedBox(
              height: 180,
              child: IgnorePointer(
                child: GoogleMap(
                  initialCameraPosition: CameraPosition(target: LatLng(place.lat, place.lng), zoom: 15.5),
                  style: MediaQuery.platformBrightnessOf(context) == Brightness.dark ? mapStyleDark : mapStyleLight,
                  liteModeEnabled: true,
                  zoomControlsEnabled: false,
                  circles: {
                    Circle(
                      circleId: const CircleId('r'),
                      center: LatLng(place.lat, place.lng),
                      radius: place.radiusM.toDouble(),
                      fillColor: KColors.brand.resolveFrom(context).withValues(alpha: 0.15),
                      strokeColor: KColors.brand.resolveFrom(context),
                      strokeWidth: 2,
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
        KSection(children: [
          KRow(leading: PlaceIconBadge(icon: place.icon, size: 32), title: place.address ?? 'Address unavailable', subtitle: 'Radius ${distanceText(place.radiusM.toDouble(), imperial: me?.settings['units'] == 'imperial')}', chevron: false),
          if (place.membersHere.isNotEmpty)
            KRow(
              icon: CupertinoIcons.person_2_fill,
              iconColor: CupertinoColors.systemGreen,
              title: 'Here now',
              value: (circle?.members ?? const <Member>[]).where((m) => place.membersHere.contains(m.userId)).map((m) => m.firstName).join(', '),
              chevron: false,
            ),
        ]),
        if (others.isEmpty)
          const KSection(header: 'Alerts', footer: 'Invite people to your circle to get alerts when they arrive or leave.', children: [])
        else
          KSection(
            header: 'Alert me when…',
            footer: 'Only you get these alerts. Alerts pause while someone has location sharing off or is in a Bubble.',
            children: [
              for (final m in others) ...[
                KRow(leading: KAvatar(initials: m.initials, color: m.avatarColor, size: 36), title: m.fullName, chevron: false),
                KSwitchRow(
                  title: 'Arrives',
                  value: alerts[m.userId]?.onArrive ?? false,
                  onChanged: (v) => _save({...alerts, m.userId: PlaceAlert(subjectId: m.userId, onArrive: v, onLeave: alerts[m.userId]?.onLeave ?? false)}),
                ),
                KSwitchRow(
                  title: 'Leaves',
                  value: alerts[m.userId]?.onLeave ?? false,
                  onChanged: (v) => _save({...alerts, m.userId: PlaceAlert(subjectId: m.userId, onArrive: alerts[m.userId]?.onArrive ?? false, onLeave: v)}),
                ),
              ],
            ],
          ),
        KSection(children: [
          KRow(
            title: 'Delete Place',
            destructive: true,
            chevron: false,
            onTap: () async {
              if (await confirmK(context, title: 'Delete ${place.name}?', message: 'Alerts for this place stop for everyone in the circle.', action: 'Delete', destructive: true) && context.mounted) {
                final ok = await runK(context, () => ref.read(repoProvider).deletePlace(widget.circleId, place.id));
                if (ok && context.mounted) {
                  ref.invalidate(placesProvider(widget.circleId));
                  context.pop();
                }
              }
            },
          ),
        ]),
      ],
    );
  }
}

// ------------------------------------------------------------------ add / edit

/// Pan the map under a fixed centre pin, choose a radius and a name.
class PlaceEditorScreen extends ConsumerStatefulWidget {
  const PlaceEditorScreen({super.key, required this.circleId, this.placeId, this.suggestedName, this.suggestedIcon});
  final String circleId;
  final String? placeId;

  /// Prefill from a suggestion in the Places list ("Add your School").
  final String? suggestedName;
  final String? suggestedIcon;
  @override
  ConsumerState<PlaceEditorScreen> createState() => _PlaceEditorScreenState();
}

class _PlaceEditorScreenState extends ConsumerState<PlaceEditorScreen> {
  final _name = TextEditingController();
  final _search = TextEditingController();
  GoogleMapController? _map;
  LatLng? _center;
  double _radius = 150;
  String _icon = 'home';
  String? _address;
  Timer? _debounce;
  bool _initialised = false;

  bool get _editing => widget.placeId != null;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (_editing) {
      final places = await ref.read(placesProvider(widget.circleId).future);
      final p = places.firstWhere((p) => p.id == widget.placeId);
      _name.text = p.name;
      _center = LatLng(p.lat, p.lng);
      _radius = p.radiusM.toDouble();
      _icon = p.icon;
      _address = p.address;
    } else {
      if (widget.suggestedName != null) _name.text = widget.suggestedName!;
      if (widget.suggestedIcon != null && placeIcons.containsKey(widget.suggestedIcon)) _icon = widget.suggestedIcon!;
      final here = await ref.read(locationEngineProvider).refreshNow();
      _center = here == null ? const LatLng(37.7749, -122.4194) : LatLng(here.lat, here.lng);
      _lookupAddress();
    }
    if (mounted) setState(() => _initialised = true);
  }

  void _onCameraMove(CameraPosition p) {
    _center = p.target;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _lookupAddress);
    setState(() {});
  }

  Future<void> _lookupAddress() async {
    final c = _center;
    if (c == null) return;
    final a = await addressFor(c.latitude, c.longitude);
    if (mounted) setState(() => _address = a);
  }

  Future<void> _searchAddress(String q) async {
    if (q.trim().isEmpty) return;
    try {
      final results = await Geocoding().locationFromAddress(q.trim());
      if (results.isEmpty) throw StateError('none');
      final r = results.first;
      await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(r.latitude, r.longitude), 16));
    } catch (_) {
      if (mounted) await showKAlert(context, title: 'Not found', message: 'We could not find that address. Try adding the city.');
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final c = _center;
    if (name.isEmpty || c == null) {
      await showKAlert(context, title: 'Name this place', message: 'Give the place a name like Home or School.');
      return;
    }
    final repo = ref.read(repoProvider);
    final ok = await runK(context, () async {
      if (_editing) {
        await repo.updatePlace(widget.circleId, widget.placeId!, {'name': name, 'icon': _icon, 'lat': c.latitude, 'lng': c.longitude, 'address': _address, 'radiusM': _radius.round()});
      } else {
        await repo.addPlace(widget.circleId, name: name, icon: _icon, lat: c.latitude, lng: c.longitude, address: _address, radiusM: _radius.round());
      }
      ref.invalidate(placesProvider(widget.circleId));
    });
    if (ok && mounted) {
      HapticFeedback.mediumImpact();
      context.pop();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        middle: Text(_editing ? 'Edit Place' : 'Add a Place'),
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.pop(), child: const Text('Cancel')),
        trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: _save, child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w600))),
        border: null,
      ),
      child: !_initialised
          ? const KLoading()
          : Column(children: [
              Expanded(
                child: Stack(alignment: Alignment.center, children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(target: _center!, zoom: 16),
                    style: MediaQuery.platformBrightnessOf(context) == Brightness.dark ? mapStyleDark : mapStyleLight,
                    onMapCreated: (m) => _map = m,
                    onCameraMove: _onCameraMove,
                    zoomControlsEnabled: false,
                    myLocationButtonEnabled: false,
                    circles: {
                      Circle(circleId: const CircleId('r'), center: _center!, radius: _radius, fillColor: brand.withValues(alpha: 0.15), strokeColor: brand, strokeWidth: 2),
                    },
                  ),
                  IgnorePointer(child: Padding(padding: const EdgeInsets.only(bottom: 36), child: Icon(CupertinoIcons.location_solid, size: 40, color: brand))),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 52,
                    left: KSpace.md,
                    right: KSpace.md,
                    child: KGlass(
                      radius: KRadius.md,
                      child: CupertinoSearchTextField(
                        controller: _search,
                        placeholder: 'Search address',
                        backgroundColor: const Color(0x00000000),
                        onSubmitted: _searchAddress,
                      ),
                    ),
                  ),
                ]),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(KSpace.md, KSpace.md, KSpace.md, MediaQuery.paddingOf(context).bottom + KSpace.md),
                color: KColors.background.resolveFrom(context),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_address ?? 'Move the map to place the pin', style: KText.subhead.secondaryIn(context), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: KSpace.sm),
                  KTextField(controller: _name, placeholder: 'Name (e.g. Home, School)', capitalization: TextCapitalization.words, maxLength: 40),
                  const SizedBox(height: KSpace.sm),
                  SizedBox(
                    height: 44,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      for (final key in placeIcons.keys)
                        Padding(
                          padding: const EdgeInsets.only(right: KSpace.xs),
                          child: GestureDetector(
                            onTap: () => setState(() => _icon = key),
                            child: Container(
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _icon == key ? brand : const Color(0x00000000), width: 2)),
                              padding: const EdgeInsets.all(2),
                              child: Semantics(selected: _icon == key, label: key, child: PlaceIconBadge(icon: key, size: 36)),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: KSpace.sm),
                  Row(children: [
                    Text('Radius', style: KText.headline),
                    const Spacer(),
                    Text(distanceText(_radius, imperial: ref.watch(meProvider).value?.settings['units'] == 'imperial'), style: KText.body.secondaryIn(context)),
                  ]),
                  SizedBox(width: double.infinity, child: CupertinoSlider(value: _radius, min: 50, max: 1500, divisions: 29, onChanged: (v) => setState(() => _radius = v))),
                ]),
              ),
            ]),
    );
  }
}
