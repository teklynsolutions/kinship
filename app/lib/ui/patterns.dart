import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../core/theme/tokens.dart';
import 'components.dart';

/// Layout patterns shared by the map, Safety and Membership screens:
/// floating map pills, plan badges, stat tiles, dashboard cards and the
/// step-by-step intro pager used before Bubbles and SOS setup.

/// A rounded pill that floats over the map (Check In, SOS, Bubble).
class KFloatingPill extends StatelessWidget {
  const KFloatingPill({super.key, required this.label, required this.icon, required this.onPressed, this.color});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Filled pill when set (used for SOS); frosted glass otherwise.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fill = color == null ? null : CupertinoDynamicColor.resolve(color!, context);
    final fg = fill == null ? KColors.brand.resolveFrom(context) : CupertinoColors.white;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: fg),
        const SizedBox(width: 6),
        Text(label, style: KText.subhead.semibold.copyWith(color: fg)),
      ]),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () {
          HapticFeedback.selectionClick();
          onPressed();
        },
        child: fill == null
            ? KGlass(radius: KRadius.pill, child: content)
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(KRadius.pill),
                  boxShadow: [BoxShadow(color: fill.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))],
                ),
                child: content,
              ),
      ),
    );
  }
}

/// Small "Plus" / "Pro" tag with a lock, shown on features the current plan lacks.
class KPlanBadge extends StatelessWidget {
  const KPlanBadge(this.plan, {super.key, this.locked = true});
  final String plan;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final c = KColors.brand.resolveFrom(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: KColors.brandSoft.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (locked) ...[Icon(CupertinoIcons.lock_fill, size: 10, color: c), const SizedBox(width: 3)],
        Text(plan, style: KText.caption2.semibold.copyWith(color: c)),
      ]),
    );
  }
}

/// A headline section title used on dashboard-style tabs (no inset-list caps).
class KSectionTitle extends StatelessWidget {
  const KSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(KSpace.md + 4, KSpace.lg, KSpace.md, KSpace.xs),
        child: Row(children: [
          Expanded(child: Text(title, style: KText.title3)),
          if (trailing != null) trailing!,
        ]),
      );
}

/// A row inside a [KDashCard]: icon tile, title, optional subtitle/badge, trailing.
class KDashRow extends StatelessWidget {
  const KDashRow({super.key, required this.icon, required this.iconColor, required this.title, this.subtitle, this.badge, this.trailing, this.onTap});
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = CupertinoDynamicColor.resolve(iconColor, context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(icon, color: c, size: 20),
          ),
          const SizedBox(width: KSpace.sm),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: KText.headline),
              if (badge != null) ...[const SizedBox(height: 3), badge!],
              if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: KText.footnote.secondaryIn(context))],
            ]),
          ),
          if (trailing != null)
            trailing!
          else if (onTap != null)
            Icon(CupertinoIcons.chevron_right, size: 14, color: KColors.tertiaryLabel.resolveFrom(context)),
        ]),
      ),
    );
  }
}

/// A rounded card holding [KDashRow]s separated by hairlines.
class KDashCard extends StatelessWidget {
  const KDashCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final sep = KColors.separator.resolveFrom(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
      child: Container(
        decoration: BoxDecoration(color: KColors.surface.resolveFrom(context), borderRadius: BorderRadius.circular(KRadius.lg)),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Padding(padding: const EdgeInsets.only(left: 68), child: Container(height: 0.5, color: sep)),
            children[i],
          ],
        ]),
      ),
    );
  }
}

/// A compact number tile (Total drives, Top speed, Contacts added).
class KStatTile extends StatelessWidget {
  const KStatTile({super.key, required this.value, required this.label, this.locked = false, this.onTap, this.tinted = true});
  final String value;
  final String label;
  final bool locked;
  final bool tinted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = KColors.brand.resolveFrom(context);
    final bg = tinted ? KColors.brandSoft.resolveFrom(context) : KColors.surface.resolveFrom(context);
    return Semantics(
      label: locked ? '$label, locked' : '$label $value',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(KSpace.sm),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(KRadius.md)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(locked ? '—' : value, style: KText.title2.copyWith(color: brand))),
              if (locked) Icon(CupertinoIcons.lock_fill, size: 13, color: brand),
            ]),
            const SizedBox(height: 2),
            Text(label, style: KText.caption1.secondaryIn(context), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/// One slide of a [KIntroPager].
class KIntroSlide {
  const KIntroSlide({required this.icon, required this.color, required this.title, required this.body, this.eyebrow});
  final IconData icon;
  final Color color;
  final String title;
  final String body;

  /// Small label above the title, e.g. "Tip".
  final String? eyebrow;
}

/// Full-screen, step-by-step explainer with page dots and a Continue button.
/// The last slide's button runs [onDone] (which usually starts the real flow).
class KIntroPager extends StatefulWidget {
  const KIntroPager({super.key, required this.title, required this.slides, required this.doneLabel, required this.onDone});
  final String title;
  final List<KIntroSlide> slides;
  final String doneLabel;
  final VoidCallback onDone;

  @override
  State<KIntroPager> createState() => _KIntroPagerState();
}

class _KIntroPagerState extends State<KIntroPager> {
  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_index == widget.slides.length - 1) {
      widget.onDone();
    } else {
      _pages.nextPage(duration: KMotion.normal, curve: KMotion.curve);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _index == widget.slides.length - 1;
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        middle: Text(widget.title),
        border: null,
        backgroundColor: KColors.background.resolveFrom(context),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Icon(CupertinoIcons.xmark, semanticLabel: 'Close'),
        ),
      ),
      child: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _index = i),
              children: [for (final s in widget.slides) _SlideView(slide: s)],
            ),
          ),
          Semantics(
            label: 'Step ${_index + 1} of ${widget.slides.length}',
            excludeSemantics: true,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < widget.slides.length; i++)
                AnimatedContainer(
                  duration: KMotion.fast,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _index ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _index ? KColors.brand.resolveFrom(context) : CupertinoColors.systemGrey4.resolveFrom(context),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.xl, KSpace.lg, KSpace.xl, KSpace.md),
            child: KButton(last ? widget.doneLabel : 'Continue', onPressed: _next),
          ),
        ]),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide});
  final KIntroSlide slide;

  @override
  Widget build(BuildContext context) {
    final c = CupertinoDynamicColor.resolve(slide.color, context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.xl),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        // Kinship's own illustration style: concentric tinted rings around a glyph.
        Container(
          width: 220,
          height: 220,
          decoration: BoxDecoration(color: c.withValues(alpha: 0.08), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(color: c.withValues(alpha: 0.14), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle, boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8))]),
              child: Icon(slide.icon, color: CupertinoColors.white, size: 40),
            ),
          ),
        ),
        const SizedBox(height: KSpace.xxl),
        if (slide.eyebrow != null) ...[
          Text(slide.eyebrow!, style: KText.footnote.semibold.copyWith(color: KColors.brand.resolveFrom(context))),
          const SizedBox(height: KSpace.xxs),
        ],
        Text(slide.title, style: KText.title2, textAlign: TextAlign.center),
        const SizedBox(height: KSpace.sm),
        Text(slide.body, style: KText.body.secondaryIn(context), textAlign: TextAlign.center),
      ]),
    );
  }
}
