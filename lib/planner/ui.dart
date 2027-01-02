// The pieces the planner's pages are built from.
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../phone_text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'format.dart';
import 'models.dart';
import 'store.dart';

/// Space between cards.
const gap = 14.0;

/// Phones and tablets: swipes work, and dragging needs a long press.
bool get isTouch => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};

/// Macs, iPhones and iPads: shortcuts are made with Cmd, not Ctrl.
bool get isApple => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => true,
  _ => false,
};

// --------------------------------------------------------------------- cards

/// A card with a heading; [action] sits at the right of it.
class TitledCard extends StatelessWidget {
  const TitledCard({
    super.key,
    required this.title,
    required this.child,
    this.action,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
    this.bleed = false,
  });
  final String title;
  final Widget child;
  final Widget? action;
  final EdgeInsets padding;
  final bool bleed; // [child] goes to the card's edges (see SideScroll)

  @override
  Widget build(BuildContext context) => PanelCard(
    padding: bleed
        ? EdgeInsets.only(top: padding.top, bottom: padding.bottom)
        : padding,
    // In a card higher than it needs to be, [child] gets the extra room.
    child: FillColumn(
      children: [
        Padding(
          padding: bleed
              ? EdgeInsets.only(left: padding.left, right: padding.right)
              : EdgeInsets.zero,
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: grotesk(size: 18, height: 1.3),
                  ),
                ),
              ),
              ?action,
            ],
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

/// Things under each other. When the place is higher than they are, one of
/// them gets the rest: the one in a [Grow], else the last.
class FillColumn extends MultiChildRenderObjectWidget {
  const FillColumn({super.key, this.space = 0, required super.children});
  final double space;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFillColumn(space);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFillColumn).space = space;
}

/// Marks the one of a [FillColumn] that takes the room that's left.
class Grow extends ParentDataWidget<_FillData> {
  const Grow({super.key, required super.child});

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _FillData;
    if (data.grows) return;
    data.grows = true;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => FillColumn;
}

class _FillData extends ContainerBoxParentData<RenderBox> {
  bool grows = false;
}

class _RenderFillColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FillData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FillData> {
  _RenderFillColumn(this._space);
  double _space;

  set space(double to) {
    if (to == _space) return;
    _space = to;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FillData) child.parentData = _FillData();
  }

  @override
  void performLayout() {
    final own = BoxConstraints.tightFor(width: constraints.maxWidth);
    var height = -_space;
    RenderBox? grows;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      c.layout(own, parentUsesSize: true);
      height += c.size.height + _space;
      if ((c.parentData! as _FillData).grows) grows = c;
    }
    grows ??= lastChild;
    final left = constraints.minHeight - height;
    if (grows != null && left > 0) {
      grows.layout(
        own.copyWith(minHeight: grows.size.height + left),
        parentUsesSize: true,
      );
    }
    var y = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      (c.parentData! as _FillData).offset = Offset(0, y);
      y += c.size.height + _space;
    }
    size = constraints.constrain(
      Size(constraints.maxWidth, math.max(0, y - _space)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// A row that scrolls sideways when it's too long, up to the edges of a card
/// that bleeds. All as high as the highest.
class SideScroll extends StatelessWidget {
  const SideScroll({
    super.key,
    required this.children,
    this.space = 10,
    this.side = 18,
  });
  final List<Widget> children;
  final double space, side;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    // Also by dragging with a mouse.
    behavior: ScrollConfiguration.of(context).copyWith(
      scrollbars: false,
      dragDevices: PointerDeviceKind.values.toSet(),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side),
      child: EvenRow(space: space, children: children),
    ),
  );
}

/// Boxes side by side, all as high as the highest: as wide as they want to
/// be, or with a width for so many [columns]. With [shares] each gets its part
/// of the width, or a fixed one where [fixed] has it.
///
/// It looks at how high they really turn out. What IntrinsicHeight expects
/// stays wrong when the font of an emoji or of another script comes in late.
class EvenRow extends MultiChildRenderObjectWidget {
  const EvenRow({
    super.key,
    required this.space,
    this.columns,
    this.shares,
    this.fixed,
    required super.children,
  });
  final double space;
  final int? columns;
  final List<int>? shares;
  final List<double?>? fixed;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEvenRow(space, columns, shares, fixed);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderEvenRow).change(space, columns, shares, fixed);
}

class _EvenRowData extends ContainerBoxParentData<RenderBox> {}

class _RenderEvenRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EvenRowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EvenRowData> {
  _RenderEvenRow(this._space, this._columns, this._shares, this._fixed);
  double _space;
  int? _columns;
  List<int>? _shares;
  List<double?>? _fixed;

  void change(
    double space,
    int? columns,
    List<int>? shares,
    List<double?>? fixed,
  ) {
    if (space == _space &&
        columns == _columns &&
        listEquals(shares, _shares) &&
        listEquals(fixed, _fixed)) {
      return;
    }
    _space = space;
    _columns = columns;
    _shares = shares;
    _fixed = fixed;
    markNeedsLayout();
  }

  /// The width of each child; null: as wide as it wants to be.
  double? Function(int i) get _widths {
    if (_columns case final n?) {
      final each = (constraints.maxWidth - _space * (n - 1)) / n;
      return (_) => each;
    }
    final shares = _shares;
    if (shares == null) return (_) => null;
    var left = constraints.maxWidth - _space * (childCount - 1), parts = 0;
    for (var i = 0; i < childCount; i++) {
      final w = _fixed?[i];
      w == null ? parts += shares[i] : left -= w;
    }
    return (i) => _fixed?[i] ?? left * shares[i] / parts;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EvenRowData) child.parentData = _EvenRowData();
  }

  @override
  void performLayout() {
    final width = _widths;
    final free = _columns == null && _shares == null;
    var height = constraints.minHeight, x = 0.0, i = 0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      c.layout(
        BoxConstraints.tightFor(width: width(i++)),
        parentUsesSize: true,
      );
      height = math.max(height, c.size.height);
    }
    i = 0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      (c.parentData! as _EvenRowData).offset = Offset(x, 0);
      x += c.size.width + _space;
      // As high as the others at least, and no fixed size: then this row also
      // hears of it when something in a child grows or shrinks.
      c.layout(
        BoxConstraints.tightFor(width: width(i++)).copyWith(minHeight: height),
        parentUsesSize: true,
      );
    }
    size = constraints.constrain(
      Size(free ? math.max(0, x - _space) : constraints.maxWidth, height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Small dots under a day, for what's planned on it.
class DayDots extends StatelessWidget {
  const DayDots(this.colors, {super.key, this.size = 5});
  final List<String> colors;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: size,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final (i, c) in colors.indexed)
          Container(
            width: size,
            height: size,
            margin: EdgeInsets.only(left: i == 0 ? 0 : 2),
            decoration: BoxDecoration(
              color: Pastel.of(c).strong,
              shape: BoxShape.circle,
            ),
          ),
      ],
    ),
  );
}

/// A quiet text button ("See all").
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.onTap, this.color});
  final String text;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: text,
    radius: 12,
    lift: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Text(
        text,
        style: inter(
          size: 13,
          weight: FontWeight.w700,
          color: color ?? TC.accent,
        ),
      ),
    ),
  );
}

/// A coloured tile: a ring with an emoji, a big number and what it counts.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    required this.emoji,
    required this.color,
    required this.deco,
    this.share,
    this.onTap,
  });
  final String value, label, emoji, color;
  final Deco deco;

  /// How far the ring has come, 0 to 1. None: no ring.
  final double? share;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of(color);
    return Pressable(
      onTap: onTap,
      label: '$value $label',
      radius: 22,
      child: Container(
        height: 126,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(22),
        ),
        child: CustomPaint(
          painter: DecoPainter(deco, tone.vivid.withValues(alpha: .38)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProgressRing(
                    share: share ?? 0,
                    color: tone.deep,
                    size: 36,
                    stroke: 3.5,
                    track: share == null
                        ? Colors.transparent
                        : tone.deep.withValues(alpha: .16),
                    child: Emoji(emoji, size: 15),
                  ),
                  const Spacer(),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: grotesk(size: 26, height: 1.15, color: Pastel.ink),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: inter(
                        size: 12.5,
                        weight: FontWeight.w500,
                        color: tone.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An emoji drawn at the middle of its line.
class Emoji extends StatelessWidget {
  const Emoji(this.text, {super.key, this.size = 20});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      text,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
      style: inter(size: size, height: 1.25),
    ),
  );
}

/// An emoji on a soft coloured square.
class EmojiTile extends StatelessWidget {
  const EmojiTile(
    this.emoji, {
    super.key,
    this.color = 'lilac',
    this.size = 42,
  });
  final String emoji, color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Pastel.of(color).soft,
      borderRadius: BorderRadius.circular(size * .32),
    ),
    child: Emoji(emoji, size: size * .46),
  );
}

/// The dark card that stands out, the same in both themes.
class NightCard extends StatelessWidget {
  const NightCard({super.key, required this.child, this.onTap, this.padding});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets? padding;

  static Color get color =>
      AppTheme.dark.value ? const Color(0xFF2D2B45) : const Color(0xFF1B1A26);
  static const text = Color(0xFFFFFFFF);
  static const muted = Color(0xFFB9B7CF);

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(24),
      ),
      child: child,
    );
    return onTap == null
        ? card
        : Pressable(onTap: onTap, radius: 24, lift: false, child: card);
  }
}

/// Nothing here yet: the mascot, a line, and what to do about it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.text,
    this.mood = Mood.calm,
    this.prop = Prop.none,
    this.color = 'lilac',
    this.size = 130,
    this.action,
  });
  final String title, text, color;
  final Mood mood;
  final Prop prop;
  final double size;
  final Widget? action;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // In a big empty card everything is bigger.
    builder: (context, c) {
      final big = c.minHeight > 420 && c.maxWidth > 420;
      // In a card longer than the window, the middle would be out of sight.
      final window = MediaQuery.sizeOf(context).height - 320;
      if (c.minHeight <= window || window < 260) return _build(big);
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: window),
          child: _build(big && window > 420),
        ),
      );
    },
  );

  Widget _build(bool big) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CustomPaint(
          painter: HaloPainter(
            Pastel.of(
              color,
            ).soft.withValues(alpha: AppTheme.dark.value ? .22 : .8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Mascot(
              size: big ? 210 : size,
              mood: mood,
              prop: prop,
              color: color,
            ),
          ),
        ),
        SizedBox(height: big ? 20 : 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: grotesk(size: big ? 25 : 17, height: 1.3),
        ),
        SizedBox(height: big ? 6 : 4),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: big ? 420 : 340),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: inter(size: big ? 16 : 14, height: 1.45, color: TC.muted),
          ),
        ),
        if (action != null) ...[const SizedBox(height: 14), action!],
      ],
    ),
  );
}

/// An empty place to fill, with a dashed edge.
class DashedBox extends StatelessWidget {
  const DashedBox({
    super.key,
    required this.text,
    required this.onTap,
    this.icon = Icons.add_rounded,
    this.height = 56,
    this.radius = 18,
  });
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: text,
    radius: radius,
    lift: false,
    child: CustomPaint(
      painter: DashPainter(TC.veil2, radius: radius),
      child: Container(
        height: height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 19, color: TC.muted),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: inter(
                  size: 13.5,
                  height: 1.35,
                  weight: FontWeight.w600,
                  color: TC.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ controls

/// A rounded box that gets ticked.
class TickBox extends StatelessWidget {
  const TickBox({
    super.key,
    required this.done,
    required this.label,
    required this.onTap,
    this.color,
    this.size = 26,
  });
  final bool done;
  final String label;
  final VoidCallback onTap;
  final Color? color; // its rim while it's open
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of('mint');
    return Semantics(
      checked: done,
      child: Pressable(
        onTap: onTap,
        label: label,
        radius: 12,
        lift: false,
        pressScale: .85,
        child: SizedBox(
          width: size + 14,
          height: size + 14,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: done ? tone.vivid : Colors.transparent,
                borderRadius: BorderRadius.circular(size * .35),
                border: Border.all(
                  color: done ? tone.vivid : color ?? TC.veil2,
                  width: 2,
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: easeOutBack,
                transitionBuilder: (child, a) =>
                    ScaleTransition(scale: a, child: child),
                child: done
                    ? Icon(
                        Icons.check_rounded,
                        size: size * .68,
                        color: Pastel.ink,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a few choices: dark pill on the chosen one.
class PillTabs<T> extends StatelessWidget {
  const PillTabs({
    super.key,
    required this.value,
    required this.options,
    required this.onPick,
    this.height = 40,
    this.expand = false,
  });
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onPick;
  final double height;
  final bool expand; // share the full width

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: TC.track,
      borderRadius: BorderRadius.circular(height / 2),
    ),
    child: Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final (v, label) in options)
          if (expand) Expanded(child: _tab(v, label)) else _tab(v, label),
      ],
    ),
  );

  Widget _tab(T v, String label) {
    final on = v == value;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: () => onPick(v),
        label: label,
        radius: height / 2,
        lift: false,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: expand ? Alignment.center : null,
          decoration: BoxDecoration(
            color: on ? TC.fill : Colors.transparent,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: inter(
                size: 13,
                weight: FontWeight.w700,
                color: on ? TC.onBerry : TC.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small pill with an icon: a filter, or a detail that opens a picker.
class SmallPill extends StatelessWidget {
  const SmallPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.emoji,
    this.on = false,
    this.count,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? emoji;
  final bool on;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final fg = on ? TC.onBerry : TC.ink;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: onTap,
        label: count == null ? label : '$label, $count',
        radius: 19,
        lift: false,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: on ? TC.fill : TC.card,
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: on ? TC.fill : TC.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (emoji != null) ...[
                Emoji(emoji!, size: 14),
                const SizedBox(width: 6),
              ] else if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(size: 13, weight: FontWeight.w600, color: fg),
                ),
              ),
              if (count != null && count! > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: inter(
                    size: 12,
                    weight: FontWeight.w700,
                    color: on ? TC.onBerry.withValues(alpha: .7) : TC.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A round button on a card: white on colours, tinted on white.
class DotButton extends StatelessWidget {
  const DotButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 36,
    this.color,
    this.iconColor,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final Color? color, iconColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Pressable(
      onTap: onTap,
      label: label,
      radius: size / 2,
      lift: false,
      pressScale: .9,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color ?? TC.track,
          ),
          child: Icon(icon, size: size * .52, color: iconColor ?? TC.ink),
        ),
      ),
    ),
  );
}

/// A thin line that fills up, with a knob at its end.
class SliderLine extends StatelessWidget {
  const SliderLine({
    super.key,
    required this.share,
    this.color = Pastel.ink,
    this.track = const Color(0x2617171F),
  });
  final double share;
  final Color color, track;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: share.clamp(0, 1)),
    duration: const Duration(milliseconds: 600),
    curve: easeRise,
    builder: (_, v, _) => SizedBox(
      height: 12,
      width: double.infinity,
      child: CustomPaint(painter: _SliderPainter(v, color, track)),
    ),
  );
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter(this.share, this.color, this.track);
  final double share;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final x = 7 + (size.width - 14) * share;
    final p = Paint()
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), p..color = track);
    canvas.drawLine(Offset(2, y), Offset(x, y), p..color = color);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, y), width: 14, height: 9),
        const Radius.circular(4.5),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.share != share || old.color != color || old.track != track;
}

// ---------------------------------------------------------------------- days

/// Hears a swipe to the left (1) or to the right (-1).
class SideSwipe extends StatefulWidget {
  const SideSwipe({super.key, required this.onSwipe, required this.child});
  final ValueChanged<int> onSwipe;
  final Widget child;

  @override
  State<SideSwipe> createState() => _SideSwipeState();
}

class _SideSwipeState extends State<SideSwipe> {
  var _gone = 0.0;

  /// A flick, or far enough: a slow phone measures no speed. Flicking back
  /// takes it back.
  void _end(DragEndDetails d) {
    final along = (d.primaryVelocity ?? 0) * _gone.sign;
    if (along > 250 || _gone.abs() > 70 && along > -250) {
      widget.onSwipe(_gone < 0 ? 1 : -1);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragStart: (_) => _gone = 0,
    onHorizontalDragUpdate: (d) => _gone += d.delta.dx,
    onHorizontalDragEnd: _end,
    child: widget.child,
  );
}

/// Monday to Sunday of [day]'s week as pills; the chosen day is filled.
/// Arrows go to the weeks around it.
class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.day,
    required this.today,
    required this.score,
    required this.marks,
    required this.onPick,
  });
  final DateTime day, today;
  final Score Function(DateTime) score; // shown up to today
  final List<String> Function(DateTime) marks; // and these for the days ahead
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final monday = weekStart(day);
    return SideSwipe(
      onSwipe: (way) => onPick(addDays(day, 7 * way)),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 5),
                child: _pill(addDays(monday, i)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(DateTime d) {
    final on = sameDay(d, day), now = sameDay(d, today);
    final s = score(d);
    final fg = on ? TC.onBerry : TC.ink;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: () => onPick(d),
        label: '${weekdayName(d)} ${d.day} ${monthName(d)}',
        radius: 20,
        lift: false,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 64,
          decoration: BoxDecoration(
            color: on ? TC.fill : TC.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: on
                  ? TC.fill
                  : now
                  ? TC.accent
                  : TC.line,
              width: now && !on ? 1.5 : 1,
            ),
          ),
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  weekdayName(d)[0],
                  style: inter(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: on ? TC.onBerry.withValues(alpha: .7) : TC.muted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${d.day}',
                  style: inter(
                    size: 16,
                    height: 1.25,
                    weight: FontWeight.w800,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 4),
                // How much of the day is done, or what's ahead.
                SizedBox(
                  width: d.isAfter(today) ? null : 18,
                  height: d.isAfter(today) ? 5 : 3,
                  child: d.isAfter(today)
                      ? DayDots(marks(d))
                      : s.of == 0
                      ? null
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: ColoredBox(
                            color: fg.withValues(alpha: .2),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: s.share,
                              child: ColoredBox(
                                color: on ? TC.onBerry : TC.accent,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small month to pick a day from. A line round a day shows how much of it
/// was done; dots mark what's planned.
class MonthPicker extends StatefulWidget {
  const MonthPicker({
    super.key,
    required this.day,
    required this.today,
    required this.onPick,
    this.score,
    this.marks,
  });
  final DateTime? day;
  final DateTime today;
  final ValueChanged<DateTime> onPick;
  final Score Function(DateTime)? score; // up to today
  final List<String> Function(DateTime)? marks; // the colours of the dots

  @override
  State<MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<MonthPicker> {
  late DateTime _month = _first(widget.day ?? widget.today);

  static DateTime _first(DateTime d) => DateTime(d.year, d.month);

  @override
  void didUpdateWidget(MonthPicker old) {
    super.didUpdateWidget(old);
    final d = widget.day;
    if (d != null && old.day != d) _month = _first(d);
  }

  void _move(int n) =>
      setState(() => _month = DateTime(_month.year, _month.month + n));

  @override
  Widget build(BuildContext context) {
    final start = weekStart(_month);
    final weeks = ((_month.weekday - 1 + daysInMonth(_month)) / 7).ceil();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: monthName(_month),
                  children: [
                    TextSpan(
                      text: '  ${_month.year}',
                      style: inter(size: 15, color: TC.muted),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: grotesk(size: 17),
              ),
            ),
            DotButton(
              icon: Icons.chevron_left_rounded,
              label: 'Previous month',
              size: 32,
              onTap: () => _move(-1),
            ),
            const SizedBox(width: 6),
            DotButton(
              icon: Icons.chevron_right_rounded,
              label: 'Next month',
              size: 32,
              onTap: () => _move(1),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final d in weekdayNames)
              Expanded(
                child: Text(
                  d.substring(0, 2),
                  textAlign: TextAlign.center,
                  style: inter(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: TC.muted,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < weeks; w++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: _day(addDays(start, w * 7 + i))),
            ],
          ),
      ],
    );
  }

  Widget _day(DateTime d) {
    final inMonth = d.month == _month.month;
    final on = widget.day != null && sameDay(d, widget.day!);
    final now = sameDay(d, widget.today);
    final past = !d.isAfter(widget.today);
    final s = inMonth && past ? widget.score?.call(d) : null;
    final some = s != null && s.of > 0;
    final marks = inMonth && !on && (!past || widget.score == null)
        ? widget.marks?.call(d)
        : null;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: () => widget.onPick(d),
        label: '${d.day} ${monthName(d)}',
        radius: 20,
        lift: false,
        child: SizedBox(
          height: 40,
          child: Center(
            child: ProgressRing(
              share: some && !on ? s.share : 0,
              color: TC.accent,
              track: some && !on ? TC.track : Colors.transparent,
              size: 34,
              stroke: 2.5,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on
                      ? TC.fill
                      : now
                      ? TC.accentTint
                      : null,
                ),
                child: ExcludeSemantics(
                  child: Stack(
                    alignment: Alignment.center,
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: Text(
                          '${d.day}',
                          style: inter(
                            size: 13,
                            weight: on || now
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: on
                                ? TC.onBerry
                                : !inMonth
                                ? TC.muted.withValues(alpha: .45)
                                : now
                                ? TC.purple
                                : TC.ink,
                          ),
                        ),
                      ),
                      if (marks != null)
                        Align(
                          alignment: const Alignment(0, .92),
                          child: DayDots(marks, size: 4),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- sheets

/// Opens [builder]'s page: a sheet from the bottom on phones, a dialog of
/// [width] on wider screens.
Future<T?> openSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = 560,
}) {
  if (isPhone(context)) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      barrierColor: TC.backdrop,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          color: TC.card,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  color: TC.veil2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: builder(context)),
            ],
          ),
        ),
      ),
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: TC.backdrop,
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(
          begin: .97,
          end: 1.0,
        ).animate(CurvedAnimation(parent: a, curve: easeOutSoft)),
        child: child,
      ),
    ),
    pageBuilder: (context, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding:
              const EdgeInsets.all(20) +
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width,
              maxHeight: math.min(MediaQuery.sizeOf(context).height - 40, 820),
            ),
            child: Material(
              color: TC.card,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(28),
              child: builder(context),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A sheet's inside: a heading with Close, a body that scrolls, and buttons
/// that stay at the bottom.
class SheetBody extends StatelessWidget {
  const SheetBody({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.buttons = const [],
  });
  final String title;
  final Widget child;
  final List<Widget> actions; // beside Close
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: grotesk(size: 20),
                ),
              ),
            ),
            for (final a in actions) ...[a, const SizedBox(width: 6)],
            DotButton(
              icon: Icons.close_rounded,
              label: 'Close',
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: child,
        ),
      ),
      if (buttons.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Row(
            children: [
              for (final (i, b) in buttons.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                b,
              ],
            ],
          ),
        ),
    ],
  );
}

/// Asks before something that matters. [other] is a second way to do it.
/// Returns 1 for [yes], 2 for [other], null for no.
Future<int?> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  String? other,
}) => openSheet<int>(
  context,
  width: 420,
  builder: (context) => SheetBody(
    title: title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text, style: inter(size: 15, height: 1.5, color: TC.muted)),
        const SizedBox(height: 18),
        PillButton(label: yes, onTap: () => Navigator.pop(context, 1)),
        if (other != null) ...[
          const SizedBox(height: 10),
          PillButton(
            label: other,
            style: PillStyle.outline,
            onTap: () => Navigator.pop(context, 2),
          ),
        ],
      ],
    ),
  ),
);

/// A menu under the widget [context] belongs to; returns what was picked.
Future<T?> pickFrom<T>(
  BuildContext context,
  List<(T, String)> options, {
  T? current,
}) async {
  final box = context.findRenderObject()! as RenderBox;
  final page =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(Offset(0, box.size.height + 6), ancestor: page);
  final picked = await showMenu<(T,)>(
    context: context,
    color: TC.card,
    elevation: 10,
    shadowColor: TC.backdrop,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: TC.line),
    ),
    position: RelativeRect.fromRect(
      at & Size(box.size.width, 0),
      Offset.zero & page.size,
    ),
    items: [
      for (final (v, label) in options)
        PopupMenuItem(
          value: (v,),
          height: 42,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: inter(
                    size: 14,
                    weight: v == current ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (v == current)
                Icon(Icons.check_rounded, size: 18, color: TC.accent),
            ],
          ),
        ),
    ],
  );
  return picked?.$1;
}

/// Picks a day, with shortcuts. Returns null when closed; (day: null) means
/// "No date".
Future<({DateTime? day})?> pickDay(
  BuildContext context, {
  required DateTime today,
  DateTime? day,
  bool canClear = false,
}) => openSheet(
  context,
  width: 380,
  builder: (context) => SheetBody(
    title: 'Pick a day',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, d) in [
              ('Today', today),
              ('Tomorrow', addDays(today, 1)),
              if (today.weekday < 6)
                ('Weekend', addDays(today, 6 - today.weekday)),
              ('Next week', addDays(weekStart(today), 7)),
              if (canClear) ('No date', null),
            ])
              SmallPill(
                label: label,
                on: d == null ? day == null : day != null && sameDay(d, day),
                onTap: () => Navigator.pop(context, (day: d)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        MonthPicker(
          day: day,
          today: today,
          onPick: (d) => Navigator.pop(context, (day: d)),
        ),
      ],
    ),
  ),
);

/// Picks a time of day, in minutes after midnight.
Future<int?> pickTime(BuildContext context, {int? time}) async {
  final t = await showTimePicker(
    context: context,
    barrierColor: TC.backdrop,
    initialTime: TimeOfDay(
      hour: (time ?? 540) ~/ 60,
      minute: (time ?? 540) % 60,
    ),
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

/// Picks how long something takes, in minutes; 0 is "not set".
Future<int?> pickLength(BuildContext context, {int? minutes}) =>
    pickFrom<int>(context, [
      (0, 'Not set'),
      for (final m in const [5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240])
        (m, length(m)),
    ], current: minutes ?? 0);

// -------------------------------------------------------------------- fields

/// A text box for the editors.
class SheetField extends StatelessWidget {
  const SheetField({
    super.key,
    required this.controller,
    required this.hint,
    this.big = false,
    this.lines = 1,
    this.autofocus = false,
    this.focusNode,
    this.maxLength,
    this.onSubmitted,
    this.onChanged,
  });
  final TextEditingController controller;
  final String hint;
  final bool big; // a name: one line of text, however many it takes
  final int lines;
  final bool autofocus;
  final FocusNode? focusNode;
  final int? maxLength;
  final ValueChanged<String>? onSubmitted, onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    contextMenuBuilder: textMenu,
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    minLines: 1,
    maxLines: lines,
    maxLength: maxLength,
    keyboardType: big ? TextInputType.text : null,
    inputFormatters: [
      if (big) FilteringTextInputFormatter.deny('\n', replacementString: ' '),
    ],
    textCapitalization: TextCapitalization.sentences,
    textInputAction: big || lines == 1 ? TextInputAction.done : null,
    onSubmitted: onSubmitted,
    onChanged: onChanged,
    style: big
        ? grotesk(size: 20, height: 1.35)
        : inter(size: 15, height: 1.45),
    decoration: InputDecoration(
      isDense: true,
      counterText: '',
      hintText: hint,
      hintMaxLines: 1,
      hintStyle: (big ? grotesk(size: 20, height: 1.35) : inter(size: 15))
          .copyWith(
            color: TC.muted.withValues(alpha: .75),
            overflow: TextOverflow.ellipsis,
          ),
      filled: true,
      fillColor: TC.track,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: _edge(Colors.transparent),
      enabledBorder: _edge(Colors.transparent),
      focusedBorder: _edge(TC.accent),
    ),
  );

  static OutlineInputBorder _edge(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: color, width: 1.5),
  );
}

/// One detail in an editor: an icon, its name, and its value to tap.
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.set = true,
    this.onClear,
  });
  final IconData icon;
  final String label, value;

  /// Gets the value's own context, to open a menu under it.
  final void Function(BuildContext context) onTap;
  final bool set; // false: shows the value as a quiet hint
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: Row(
      children: [
        Icon(icon, size: 19, color: TC.muted),
        const SizedBox(width: 12),
        Text(label, style: inter(size: 14.5, weight: FontWeight.w500)),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Builder(
              builder: (context) => Pressable(
                onTap: () => onTap(context),
                label: '$label: $value',
                radius: 17,
                lift: false,
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  decoration: BoxDecoration(
                    color: TC.track,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(
                        size: 13.5,
                        weight: set ? FontWeight.w700 : FontWeight.w500,
                        color: set ? TC.ink : TC.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (onClear != null && set) ...[
          const SizedBox(width: 4),
          DotButton(
            icon: Icons.close_rounded,
            label: 'Clear ${label.toLowerCase()}',
            size: 30,
            color: Colors.transparent,
            iconColor: TC.muted,
            onTap: onClear,
          ),
        ],
      ],
    ),
  );
}

/// One detail that's on or off.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: Row(
      children: [
        Icon(icon, size: 19, color: TC.muted),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: inter(size: 14.5, weight: FontWeight.w500)),
        ),
        Semantics(
          label: label,
          child: Switch(value: value, onChanged: onChanged),
        ),
      ],
    ),
  );
}

/// The colours to choose from, as round swatches.
class ColorRow extends StatelessWidget {
  const ColorRow({super.key, required this.value, required this.onPick});
  final String value;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final name in Pastel.names)
        Semantics(
          selected: name == value,
          child: Pressable(
            onTap: () => onPick(name),
            label: 'Colour $name',
            radius: 19,
            lift: false,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Pastel.of(name).vivid,
                border: Border.all(
                  color: name == value ? TC.ink : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: name == value
                  ? const Icon(Icons.check_rounded, size: 19, color: Pastel.ink)
                  : null,
            ),
          ),
        ),
    ],
  );
}

/// Emojis to choose from; the last box takes any other one.
class EmojiRow extends StatefulWidget {
  const EmojiRow({
    super.key,
    required this.value,
    required this.options,
    required this.onPick,
  });
  final String value;
  final List<String> options;
  final ValueChanged<String> onPick;

  @override
  State<EmojiRow> createState() => _EmojiRowState();
}

class _EmojiRowState extends State<EmojiRow> {
  late final _own = TextEditingController(
    text: widget.options.contains(widget.value) ? '' : widget.value,
  );

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final e in widget.options)
        Semantics(
          selected: e == widget.value,
          child: Pressable(
            onTap: () {
              _own.clear();
              widget.onPick(e);
            },
            label: 'Icon $e',
            radius: 13,
            lift: false,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: e == widget.value ? TC.accentTint : TC.track,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: e == widget.value ? TC.accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Emoji(e, size: 19),
            ),
          ),
        ),
      SizedBox(
        width: 86,
        height: 40,
        child: TextField(
          contextMenuBuilder: textMenu,
          controller: _own,
          textAlign: TextAlign.center,
          style: inter(size: 16),
          onChanged: (v) {
            final c = v.trim().characters;
            if (c.isEmpty) return;
            widget.onPick(c.last);
            if (c.length > 1) _own.text = c.last;
          },
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Other',
            hintStyle: inter(size: 13, color: TC.muted),
            filled: true,
            fillColor: TC.track,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    ],
  );
}

/// The days of the week to switch on and off, Monday first.
class WeekdayRow extends StatelessWidget {
  const WeekdayRow({super.key, required this.days, required this.onChanged});
  final List<int> days;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var d = 1; d <= 7; d++)
        Expanded(
          child: Center(
            child: Semantics(
              selected: days.contains(d),
              child: Pressable(
                onTap: () => onChanged(
                  days.contains(d)
                      ? [...days.where((x) => x != d)]
                      : ([...days, d]..sort()),
                ),
                label: weekdayNames[d - 1],
                radius: 19,
                lift: false,
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: days.contains(d) ? TC.fill : TC.track,
                  ),
                  child: Text(
                    weekdayNames[d - 1][0],
                    style: inter(
                      size: 14,
                      weight: FontWeight.w700,
                      color: days.contains(d) ? TC.onBerry : TC.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
