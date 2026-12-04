import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Kinship design tokens, built on Apple's Human Interface Guidelines.
///
/// Colors are iOS system colors (they adapt to light/dark and increased
/// contrast automatically). The brand accent is a deep violet close to iOS
/// indigo so it sits naturally next to system UI.
abstract final class KColors {
  static const brand = CupertinoDynamicColor.withBrightnessAndContrast(
    color: Color(0xFF5B4CF0),
    darkColor: Color(0xFF7D70FF),
    highContrastColor: Color(0xFF4433D6),
    darkHighContrastColor: Color(0xFF9A90FF),
  );
  static const brandSoft = CupertinoDynamicColor.withBrightness(
    color: Color(0x1A5B4CF0),
    darkColor: Color(0x337D70FF),
  );
  static const danger = CupertinoColors.systemRed;
  static const success = CupertinoColors.systemGreen;
  static const warning = CupertinoColors.systemOrange;
  static const info = CupertinoColors.systemBlue;

  static const background = CupertinoColors.systemGroupedBackground;
  static const surface = CupertinoColors.secondarySystemGroupedBackground;
  static const surfaceElevated = CupertinoColors.tertiarySystemGroupedBackground;
  static const fill = CupertinoColors.tertiarySystemFill;
  static const separator = CupertinoColors.separator;
  static const label = CupertinoColors.label;
  static const secondaryLabel = CupertinoColors.secondaryLabel;
  static const tertiaryLabel = CupertinoColors.tertiaryLabel;

  /// Translucent material for floating bars over the map. Used sparingly.
  static const glass = CupertinoDynamicColor.withBrightness(
    color: Color(0xCCF9F9FB),
    darkColor: Color(0xB81C1C1E),
  );

  static const avatarPalette = [
    Color(0xFF5E5CE6), Color(0xFFFF375F), Color(0xFF30B0C7), Color(0xFFFF9F0A),
    Color(0xFF34C759), Color(0xFFAF52DE), Color(0xFF007AFF),
  ];
}

abstract final class KSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const huge = 48.0;
}

abstract final class KRadius {
  static const sm = 8.0;
  static const md = 12.0; // inset grouped lists
  static const lg = 16.0;
  static const xl = 22.0; // sheets / cards
  static const pill = 999.0;
}

/// The iOS Dynamic Type ramp (Large size). On iOS the system font is SF Pro;
/// SF cannot be shipped on Android, so Android uses Inter, its closest match.
abstract final class KText {
  /// Lets screenshot tests render with a locally loaded font.
  static String? debugFamily;
  static String? get _family => debugFamily ?? (Platform.isIOS ? null : GoogleFonts.inter().fontFamily);

  static TextStyle _s(double size, FontWeight weight, double tracking, double height) => TextStyle(
        fontFamily: _family,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: tracking,
        height: height / size,
        // No color here: text inherits the theme's label color, which the
        // Cupertino theme resolves for light, dark and high-contrast modes.
        decoration: TextDecoration.none,
      );

  static final largeTitle = _s(34, FontWeight.w700, 0.37, 41);
  static final title1 = _s(28, FontWeight.w700, 0.36, 34);
  static final title2 = _s(22, FontWeight.w700, 0.35, 28);
  static final title3 = _s(20, FontWeight.w600, 0.38, 25);
  static final headline = _s(17, FontWeight.w600, -0.41, 22);
  static final body = _s(17, FontWeight.w400, -0.41, 22);
  static final callout = _s(16, FontWeight.w400, -0.32, 21);
  static final subhead = _s(15, FontWeight.w400, -0.24, 20);
  static final footnote = _s(13, FontWeight.w400, -0.08, 18);
  static final caption1 = _s(12, FontWeight.w400, 0, 16);
  static final caption2 = _s(11, FontWeight.w400, 0.07, 13);
}

extension KTextX on TextStyle {
  TextStyle get semibold => copyWith(fontWeight: FontWeight.w600);
  TextStyle get bold => copyWith(fontWeight: FontWeight.w700);
  /// Adaptive colors must be resolved against a context to follow dark mode.
  TextStyle secondaryIn(BuildContext context) => copyWith(color: KColors.secondaryLabel.resolveFrom(context));
  TextStyle tertiaryIn(BuildContext context) => copyWith(color: KColors.tertiaryLabel.resolveFrom(context));
  TextStyle tint(Color c) => copyWith(color: c);
}

abstract final class KMotion {
  static const fast = Duration(milliseconds: 180);
  static const normal = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 420);
  /// Close to UIKit's default spring.
  static const curve = Curves.easeOutCubic;
}
