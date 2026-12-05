import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';

/// Bottom tab bar: Location · Safety · Membership.
/// Driving lives inside Safety (Driving Safety section), as three focused tabs
/// keep the map one tap away and match how families use the app.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: Column(children: [
        Expanded(child: shell),
        CupertinoTabBar(
          currentIndex: shell.currentIndex,
          activeColor: KColors.brand.resolveFrom(context),
          backgroundColor: KColors.glass.resolveFrom(context),
          onTap: (i) {
            HapticFeedback.selectionClick();
            shell.goBranch(i, initialLocation: i == shell.currentIndex);
          },
          items: const [
            BottomNavigationBarItem(icon: Icon(CupertinoIcons.map), activeIcon: Icon(CupertinoIcons.map_fill), label: 'Location'),
            BottomNavigationBarItem(icon: Icon(CupertinoIcons.shield), activeIcon: Icon(CupertinoIcons.shield_fill), label: 'Safety'),
            BottomNavigationBarItem(icon: Icon(CupertinoIcons.star), activeIcon: Icon(CupertinoIcons.star_fill), label: 'Membership'),
          ],
        ),
      ]),
    );
  }
}
