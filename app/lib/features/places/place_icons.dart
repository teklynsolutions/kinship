import 'package:cupertino_ui/cupertino_ui.dart';

const placeIcons = <String, (IconData, Color)>{
  'home': (CupertinoIcons.house_fill, CupertinoColors.systemIndigo),
  'school': (CupertinoIcons.book_fill, CupertinoColors.systemOrange),
  'work': (CupertinoIcons.briefcase_fill, CupertinoColors.systemBrown),
  'gym': (CupertinoIcons.sportscourt_fill, CupertinoColors.systemGreen),
  'store': (CupertinoIcons.cart_fill, CupertinoColors.systemTeal),
  'heart': (CupertinoIcons.heart_fill, CupertinoColors.systemPink),
  'pin': (CupertinoIcons.location_solid, CupertinoColors.systemBlue),
};

class PlaceIconBadge extends StatelessWidget {
  const PlaceIconBadge({super.key, required this.icon, this.size = 40});
  final String icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (glyph, color) = placeIcons[icon] ?? placeIcons['pin']!;
    final c = CupertinoDynamicColor.resolve(color, context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.15), shape: BoxShape.circle),
      child: Icon(glyph, color: c, size: size * 0.5),
    );
  }
}
