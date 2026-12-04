import 'package:cupertino_ui/cupertino_ui.dart';

import 'tokens.dart';

CupertinoThemeData kinshipTheme(Brightness? brightness) {
  return CupertinoThemeData(
    brightness: brightness,
    primaryColor: KColors.brand,
    primaryContrastingColor: CupertinoColors.white,
    scaffoldBackgroundColor: KColors.background,
    barBackgroundColor: KColors.glass,
    applyThemeToAll: true,
    textTheme: CupertinoTextThemeData(
      primaryColor: KColors.brand,
      textStyle: KText.body.copyWith(color: KColors.label),
      actionTextStyle: KText.body.copyWith(color: KColors.brand),
      navTitleTextStyle: KText.headline.copyWith(color: KColors.label),
      navLargeTitleTextStyle: KText.largeTitle.copyWith(color: KColors.label),
      tabLabelTextStyle: KText.caption2.copyWith(fontWeight: FontWeight.w500, color: CupertinoColors.inactiveGray),
    ),
  );
}
