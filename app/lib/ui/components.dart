import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../core/net/api.dart';
import '../core/theme/tokens.dart';

// ============================================================== buttons

enum KButtonStyle { filled, tinted, gray, plain, destructive }

/// iOS 17+ style button: large rounded rectangle for primary actions,
/// tinted / gray for secondary ones. Shows a spinner while [onPressed] runs.
class KButton extends StatefulWidget {
  const KButton(this.label, {super.key, this.onPressed, this.style = KButtonStyle.filled, this.icon, this.expand = true, this.small = false});

  final String label;
  final FutureOr<void> Function()? onPressed;
  final KButtonStyle style;
  final IconData? icon;
  final bool expand;
  final bool small;

  @override
  State<KButton> createState() => _KButtonState();
}

class _KButtonState extends State<KButton> {
  bool _busy = false;
  bool _down = false;

  Future<void> _tap() async {
    if (_busy || widget.onPressed == null) return;
    HapticFeedback.lightImpact();
    final result = widget.onPressed!();
    if (result is Future) {
      setState(() => _busy = true);
      try {
        await result;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    final enabled = widget.onPressed != null;
    final (Color bg, Color fg) = switch (widget.style) {
      KButtonStyle.filled => (brand, CupertinoColors.white),
      KButtonStyle.tinted => (KColors.brandSoft.resolveFrom(context), brand),
      KButtonStyle.gray => (KColors.fill.resolveFrom(context), brand),
      KButtonStyle.plain => (const Color(0x00000000), brand),
      KButtonStyle.destructive => (CupertinoColors.systemRed.resolveFrom(context).withValues(alpha: 0.12), CupertinoColors.systemRed.resolveFrom(context)),
    };
    final height = widget.small ? 34.0 : 50.0;
    final text = (widget.small ? KText.subhead : KText.headline).copyWith(color: fg, fontWeight: FontWeight.w600);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: _tap,
        child: AnimatedOpacity(
          duration: KMotion.fast,
          opacity: !enabled ? 0.4 : (_down ? 0.7 : 1),
          child: AnimatedScale(
            duration: KMotion.fast,
            scale: _down ? 0.98 : 1,
            child: Container(
              height: height,
              width: widget.expand ? double.infinity : null,
              padding: EdgeInsets.symmetric(horizontal: widget.small ? 14 : 20),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(widget.small ? KRadius.pill : 14)),
              alignment: Alignment.center,
              child: _busy
                  ? CupertinoActivityIndicator(color: fg)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null) ...[Icon(widget.icon, size: widget.small ? 16 : 19, color: fg), const SizedBox(width: 6)],
                        Flexible(child: Text(widget.label, style: text, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round icon button used on top of the map.
class KCircleButton extends StatelessWidget {
  const KCircleButton({super.key, required this.icon, required this.onPressed, this.semanticLabel, this.badge = 0, this.tint});
  final IconData icon;
  final VoidCallback onPressed;
  final String? semanticLabel;
  final int badge;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () {
          HapticFeedback.selectionClick();
          onPressed();
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            KGlass(
              radius: 22,
              child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 21, color: tint ?? KColors.label.resolveFrom(context))),
            ),
            if (badge > 0) Positioned(right: -2, top: -2, child: KBadge(badge)),
          ],
        ),
      ),
    );
  }
}

class KBadge extends StatelessWidget {
  const KBadge(this.count, {super.key});
  final int count;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(color: CupertinoColors.systemRed.resolveFrom(context), borderRadius: BorderRadius.circular(9)),
        alignment: Alignment.center,
        child: Text(count > 99 ? '99+' : '$count', style: KText.caption2.copyWith(color: CupertinoColors.white, fontWeight: FontWeight.w600)),
      );
}

// ============================================================== surfaces

/// Light frosted material for floating controls over the map.
/// Kept subtle on purpose: a soft blur, no heavy refraction effects.
class KGlass extends StatelessWidget {
  const KGlass({super.key, required this.child, this.radius = KRadius.lg, this.padding});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: KColors.glass.resolveFrom(context),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: CupertinoColors.white.withValues(alpha: 0.18), width: 0.5),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class KCard extends StatelessWidget {
  const KCard({super.key, required this.child, this.padding = const EdgeInsets.all(KSpace.md), this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(color: KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
      child: child,
    );
    return onTap == null ? card : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

// ============================================================== grouped lists (iOS Settings style)

class KSection extends StatelessWidget {
  const KSection({super.key, this.header, this.footer, required this.children});
  final String? header;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return CupertinoListSection.insetGrouped(
      header: header == null ? null : Text(header!.toUpperCase(), style: KText.footnote.secondaryIn(context)),
      footer: footer == null ? null : Text(footer!, style: KText.footnote.secondaryIn(context)),
      backgroundColor: const Color(0x00000000),
      decoration: BoxDecoration(color: KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
      margin: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.lg),
      children: children,
    );
  }
}

/// A Settings-style row: colored rounded-square icon, title, optional subtitle and trailing.
class KRow extends StatelessWidget {
  const KRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron = true,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final lead = leading ??
        (icon == null
            ? null
            : Container(
                width: 29,
                height: 29,
                decoration: BoxDecoration(color: CupertinoDynamicColor.resolve(iconColor ?? KColors.brand, context), borderRadius: BorderRadius.circular(7)),
                child: Icon(icon, color: CupertinoColors.white, size: 17),
              ));
    return CupertinoListTile(
      leading: lead,
      leadingSize: leading != null ? 40 : 29,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 14, 10),
      title: Text(title, style: KText.body.copyWith(color: destructive ? CupertinoColors.systemRed.resolveFrom(context) : null)),
      subtitle: subtitle == null ? null : Text(subtitle!, style: KText.footnote.secondaryIn(context), maxLines: 2),
      additionalInfo: value == null ? null : Text(value!, style: KText.body.secondaryIn(context)),
      trailing: trailing ?? (onTap != null && chevron ? const CupertinoListTileChevron() : null),
      onTap: onTap,
    );
  }
}

class KSwitchRow extends StatelessWidget {
  const KSwitchRow({super.key, required this.title, this.subtitle, this.icon, this.iconColor, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => KRow(
        title: title,
        subtitle: subtitle,
        icon: icon,
        iconColor: iconColor,
        chevron: false,
        trailing: CupertinoSwitch(value: value, onChanged: onChanged, activeTrackColor: CupertinoColors.systemGreen.resolveFrom(context)),
      );
}

// ============================================================== inputs

class KTextField extends StatelessWidget {
  const KTextField({
    super.key,
    this.controller,
    required this.placeholder,
    this.keyboardType,
    this.obscure = false,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.autofocus = false,
    this.capitalization = TextCapitalization.none,
    this.prefix,
    this.maxLength,
    this.onChanged,
  });

  final TextEditingController? controller;
  final String placeholder;
  final TextInputType? keyboardType;
  final bool obscure;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final TextCapitalization capitalization;
  final Widget? prefix;
  final int? maxLength;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return CupertinoTextField(
      controller: controller,
      placeholder: placeholder,
      placeholderStyle: KText.body.tertiaryIn(context),
      style: KText.body,
      keyboardType: keyboardType,
      obscureText: obscure,
      enableSuggestions: !obscure,
      autocorrect: !obscure && keyboardType != TextInputType.emailAddress,
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      autofocus: autofocus,
      textCapitalization: capitalization,
      maxLength: maxLength,
      prefix: prefix,
      clearButtonMode: obscure ? OverlayVisibilityMode.never : OverlayVisibilityMode.editing,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.md)),
    );
  }
}

/// Six separate digit boxes backed by one hidden field (supports SMS/email code autofill and paste).
class KCodeInput extends StatefulWidget {
  const KCodeInput({super.key, this.length = 6, required this.onCompleted, this.alphanumeric = false, this.controller});
  final int length;
  final ValueChanged<String> onCompleted;
  final bool alphanumeric;
  final TextEditingController? controller;

  @override
  State<KCodeInput> createState() => _KCodeInputState();
}

class _KCodeInputState extends State<KCodeInput> {
  late final TextEditingController _c = widget.controller ?? TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      setState(() {});
      if (_c.text.length == widget.length) widget.onCompleted(_c.text);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    return GestureDetector(
      onTap: () => _focus.requestFocus(),
      child: Stack(
        children: [
          Opacity(
            opacity: 0,
            child: CupertinoTextField(
              controller: _c,
              focusNode: _focus,
              autofocus: true,
              maxLength: widget.length,
              keyboardType: widget.alphanumeric ? TextInputType.text : TextInputType.number,
              textCapitalization: TextCapitalization.characters,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.allow(widget.alphanumeric ? RegExp('[A-Za-z0-9]') : RegExp('[0-9]')),
                TextInputFormatter.withFunction((_, v) => v.copyWith(text: v.text.toUpperCase())),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(widget.length, (i) {
              final char = i < _c.text.length ? _c.text[i] : '';
              final active = i == _c.text.length && _focus.hasFocus;
              return AnimatedContainer(
                duration: KMotion.fast,
                width: 48,
                height: 58,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: KColors.surface.resolveFrom(context),
                  borderRadius: BorderRadius.circular(KRadius.md),
                  border: Border.all(color: active ? brand : const Color(0x00000000), width: 2),
                ),
                child: Text(char, style: KText.title2),
              );
            }),
          ),
        ],
      ),
    );
  }
}

// ============================================================== people

class KAvatar extends StatelessWidget {
  const KAvatar({super.key, required this.initials, required this.color, this.size = 44, this.ring});
  final String initials;
  final Color color;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring == null ? 0 : 2.5),
      decoration: BoxDecoration(shape: BoxShape.circle, color: ring ?? const Color(0x00000000)),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, Color.lerp(color, const Color(0xFF000000), 0.18)!]),
          border: Border.all(color: CupertinoColors.white, width: ring == null ? 0 : 2),
        ),
        alignment: Alignment.center,
        child: Text(initials.toUpperCase(), style: KText.headline.copyWith(color: CupertinoColors.white, fontSize: size * 0.38)),
      ),
    );
  }
}

class KBattery extends StatelessWidget {
  const KBattery({super.key, required this.level, this.charging = false});
  final int level;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    final color = charging
        ? CupertinoColors.systemGreen
        : level <= 10
            ? CupertinoColors.systemRed
            : level <= 20
                ? CupertinoColors.systemOrange
                : CupertinoColors.secondaryLabel;
    final icon = charging
        ? CupertinoIcons.battery_charging
        : level > 70
            ? CupertinoIcons.battery_full
            : level > 25
                ? CupertinoIcons.battery_75_percent
                : CupertinoIcons.battery_25_percent;
    return Semantics(
      label: 'Battery $level percent${charging ? ', charging' : ''}',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 20, color: color.resolveFrom(context)),
        const SizedBox(width: 3),
        Text('$level%', style: KText.caption1.copyWith(color: color.resolveFrom(context))),
      ]),
    );
  }
}

// ============================================================== states & feedback

class KEmptyState extends StatelessWidget {
  const KEmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(KSpace.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: KColors.brandSoft.resolveFrom(context), shape: BoxShape.circle),
            child: Icon(icon, size: 34, color: KColors.brand.resolveFrom(context)),
          ),
          const SizedBox(height: KSpace.md),
          Text(title, style: KText.title3, textAlign: TextAlign.center),
          const SizedBox(height: KSpace.xs),
          Text(message, style: KText.subhead.secondaryIn(context), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: KSpace.lg), action!],
        ]),
      ),
    );
  }
}

class KLoading extends StatelessWidget {
  const KLoading({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: CupertinoActivityIndicator(radius: 12));
}

class KErrorView extends StatelessWidget {
  const KErrorView({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => KEmptyState(
        icon: CupertinoIcons.wifi_exclamationmark,
        title: 'Could not load',
        message: error is ApiException ? '$error' : 'Something went wrong. Please try again.',
        action: KButton('Try again', expand: false, style: KButtonStyle.tinted, onPressed: onRetry),
      );
}

String errorText(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

Future<void> showKAlert(BuildContext context, {required String title, String? message, String ok = 'OK'}) {
  return showCupertinoDialog<void>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: Text(ok))],
    ),
  );
}

Future<bool> confirmK(BuildContext context, {required String title, String? message, required String action, bool destructive = false}) async {
  final r = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        CupertinoDialogAction(isDestructiveAction: destructive, isDefaultAction: !destructive, onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return r ?? false;
}

/// Runs [task]; on failure shows the server's message in an alert. Returns success.
Future<bool> runK(BuildContext context, Future<void> Function() task, {String? success}) async {
  try {
    await task();
    if (success != null && context.mounted) showKToast(context, success);
    return true;
  } catch (e) {
    if (context.mounted) await showKAlert(context, title: 'Could not complete', message: errorText(e));
    return false;
  }
}

/// A small pill that drops from the top, like iOS system banners.
void showKToast(BuildContext context, String message, {IconData icon = CupertinoIcons.checkmark_circle_fill}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (c) => _Toast(message: message, icon: icon, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.message, required this.icon, required this.onDone});
  final String message;
  final IconData icon;
  final VoidCallback onDone;
  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: KMotion.normal)..forward();

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 2200), () async {
      if (!mounted) return;
      await _c.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 0,
      right: 0,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, -1.5), end: Offset.zero).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack)),
        child: Center(
          child: Semantics(
            liveRegion: true,
            child: KGlass(
              radius: KRadius.pill,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(widget.icon, size: 20, color: CupertinoColors.systemGreen.resolveFrom(context)),
                const SizedBox(width: 8),
                Text(widget.message, style: KText.subhead.semibold),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grabber shown at the top of bottom sheets.
class KGrabber extends StatelessWidget {
  const KGrabber({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.only(top: 6, bottom: 8),
          width: 36,
          height: 5,
          decoration: BoxDecoration(color: CupertinoColors.systemGrey3.resolveFrom(context), borderRadius: BorderRadius.circular(3)),
        ),
      );
}

/// Standard page: large-title navigation bar that collapses on scroll, grouped background.
class KPage extends StatelessWidget {
  const KPage({super.key, required this.title, required this.children, this.trailing, this.leading, this.previousPageTitle, this.largeTitle = true, this.bottom});
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final Widget? leading;
  final String? previousPageTitle;
  final bool largeTitle;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      child: Column(children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (largeTitle)
                CupertinoSliverNavigationBar(
                  largeTitle: Text(title),
                  trailing: trailing,
                  leading: leading,
                  previousPageTitle: previousPageTitle,
                  border: null,
                  backgroundColor: KColors.background.resolveFrom(context).withValues(alpha: 0.92),
                )
              else
                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top)),
              SliverPadding(
                padding: const EdgeInsets.only(top: KSpace.xs, bottom: KSpace.huge),
                sliver: SliverList(delegate: SliverChildListDelegate(children)),
              ),
            ],
          ),
        ),
        if (bottom != null) SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.xs, KSpace.md, KSpace.xs), child: bottom)),
      ]),
    );
  }
}
