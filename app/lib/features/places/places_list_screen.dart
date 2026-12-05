import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import 'place_icons.dart';

/// The circle's places, opened from the "Places" button on the map sheet.
/// Common places the circle has not added yet appear as one-tap suggestions.
class PlacesListScreen extends ConsumerWidget {
  const PlacesListScreen({super.key, required this.circleId});
  final String circleId;

  static const _suggestions = [
    ('Home', 'home'),
    ('School', 'school'),
    ('Work', 'work'),
    ('Gym', 'gym'),
    ('Grocery Store', 'store'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(placesProvider(circleId));
    final list = places.value ?? const <Place>[];
    final taken = {for (final p in list) p.icon};
    final names = {for (final p in list) p.name.toLowerCase()};
    final missing = _suggestions.where((s) => !taken.contains(s.$2) && !names.contains(s.$1.toLowerCase())).toList();

    return KPage(
      title: 'Places',
      leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => context.pop(), child: const Text('Done')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md + 4, 0, KSpace.md, KSpace.sm),
          child: Text('Get an alert when someone arrives at or leaves a place.', style: KText.subhead.secondaryIn(context)),
        ),
        KSection(children: [
          KRow(
            leading: const _AddCircle(),
            title: 'Add a New Place',
            onTap: () => context.push('/places/$circleId/new'),
          ),
          if (places.isLoading && list.isEmpty) const Padding(padding: EdgeInsets.all(KSpace.lg), child: KLoading()),
          for (final p in list)
            KRow(
              leading: PlaceIconBadge(icon: p.icon, size: 32),
              title: p.name,
              subtitle: p.membersHere.isEmpty ? (p.address ?? 'No one here now') : '${p.membersHere.length} here now',
              trailing: p.myAlerts.isNotEmpty ? Icon(CupertinoIcons.bell_fill, size: 15, color: KColors.brand.resolveFrom(context)) : null,
              onTap: () => context.push('/places/$circleId/${p.id}'),
            ),
        ]),
        if (missing.isNotEmpty)
          KSection(
            header: 'Suggested',
            children: [
              for (final (name, icon) in missing)
                KRow(
                  leading: PlaceIconBadge(icon: icon, size: 32),
                  title: 'Add your $name',
                  onTap: () => context.push(Uri(path: '/places/$circleId/new', queryParameters: {'name': name, 'icon': icon}).toString()),
                ),
            ],
          ),
      ],
    );
  }
}

class _AddCircle extends StatelessWidget {
  const _AddCircle();
  @override
  Widget build(BuildContext context) => Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: KColors.brand.resolveFrom(context), shape: BoxShape.circle),
        child: const Icon(CupertinoIcons.add, color: CupertinoColors.white, size: 18),
      );
}
