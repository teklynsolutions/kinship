# Design system

Kinship follows Apple's Human Interface Guidelines on both platforms. The app is built on
`cupertino_ui` (Flutter's iOS widget library) and does not use Material widgets.

## Principles
- **Native first**: large-title navigation, inset grouped lists, action sheets, alert dialogs, sliding segmented controls, swipe-back.
- **The map is the product**: floating controls and a draggable sheet keep the map visible.
- **Restrained translucency**: a light frosted material (`KGlass`) only on controls floating over the map and on the tab bar.
- **Calm by default, loud when it matters**: neutral system colors everywhere; red is reserved for SOS and destructive actions.

## Navigation and layout
Information architecture follows the established pattern for family-safety apps (reviewed against Life360's
iOS flows for structure only; Kinship keeps its own colors, illustrations and copy):
- **Three tabs**: Location, Safety, Membership. Driving lives inside Safety.
- **Location**: settings gear, circle switcher pill and messages float at the top of the map. A **People** sheet
  (title + Places button) lists members with battery under the avatar. **Check In**, **SOS** and **Map style**
  float just above the sheet and fade out when it is expanded. Places open as their own list with one-tap
  suggestions (Home, School, Work, Gym, Grocery Store).
- **Safety**: a dashboard. SOS card, a setup nudge until contacts and PIN exist, two stat tiles, then
  Driving Safety, Digital Safety and Help Nearby cards. Paid features show a plan badge rather than hiding.
- **Membership**: hero card for the current plan, "Included in …" benefits, then what each upgrade adds.
- **Explain before asking**: Bubbles and SOS open with a short step-by-step pager (`KIntroPager`) before the
  real setup. The Bubble explainer shows once (`seenBubbleIntro` setting); the SOS setup nudge stays until
  emergency contacts and a PIN exist.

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

Patterns (`app/lib/ui/patterns.dart`): `KFloatingPill` (map actions), `KPlanBadge` (lock + plan name),
`KSectionTitle`, `KDashCard` + `KDashRow` (dashboard cards with round icon tiles), `KStatTile`,
`KIntroPager` + `KIntroSlide` (step-by-step explainers with page dots).

## Accessibility
Semantic labels on custom controls (battery, SOS, map buttons, invite codes), live regions for errors and toasts,
44 pt minimum touch targets, system Dynamic Type and dark mode respected.
