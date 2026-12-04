# Design system

Kinship follows Apple's Human Interface Guidelines on both platforms. The app is built on
`cupertino_ui` (Flutter's iOS widget library) and does not use Material widgets.

## Principles
- **Native first**: large-title navigation, inset grouped lists, action sheets, alert dialogs, sliding segmented controls, swipe-back.
- **The map is the product**: floating controls and a draggable sheet keep the map visible.
- **Restrained translucency**: a light frosted material (`KGlass`) only on controls floating over the map and on the tab bar.
- **Calm by default, loud when it matters**: neutral system colors everywhere; red is reserved for SOS and destructive actions.

## Tokens (`app/lib/core/theme/tokens.dart`)
- **Color**: iOS system colors (adapt to dark mode and increased contrast). Brand violet `#5B4CF0` / dark `#7D70FF`.
- **Type**: SF Pro on iOS (system font), Inter on Android (SF cannot be shipped on Android). iOS Dynamic Type ramp:
  Large Title 34, Title 1 28, Title 2 22, Title 3 20, Headline 17 semibold, Body 17, Callout 16, Subhead 15, Footnote 13, Caption 12/11.
- **Spacing**: 4, 8, 12, 16, 20, 24, 32, 48. **Radius**: 8, 12 (lists), 16, 22 (sheets), pill.
- **Motion**: 180 / 280 / 420 ms, ease-out cubic; haptics on primary actions, selection changes and SOS.

## Components (`app/lib/ui/components.dart`)
`KButton` (filled, tinted, gray, plain, destructive; built-in loading state), `KCircleButton`, `KGlass`, `KCard`,
`KSection` + `KRow` + `KSwitchRow` (Settings-style rows with colored icon tiles), `KTextField`, `KCodeInput`,
`KAvatar`, `KBattery`, `KBadge`, `KEmptyState`, `KErrorView`, `KPage`, `showKToast`, `confirmK`, `runK`.

## Accessibility
Semantic labels on custom controls (battery, SOS, map buttons, invite codes), live regions for errors and toasts,
44 pt minimum touch targets, system Dynamic Type and dark mode respected.
