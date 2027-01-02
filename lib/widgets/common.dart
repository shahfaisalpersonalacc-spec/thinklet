import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../phone_text.dart';
import '../theme.dart';

/// Button base: hover lift, press shrink, keyboard focus ring.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.label,
    this.whole = true,
    this.radius = 16,
    this.lift = true,
    this.pressScale = 0.95,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? label;

  /// [label] says it all, so a screen reader skips what's inside. Not for a
  /// card with buttons or text of its own.
  final bool whole;
  final double radius;
  final bool lift;
  final double pressScale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false, _down = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapUp: enabled ? (_) => setState(() => _down = false) : null,
          onTapCancel: enabled ? () => setState(() => _down = false) : null,
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? widget.pressScale : 1,
            duration: const Duration(milliseconds: 150),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              transform: Matrix4.translationValues(
                0,
                _hover && widget.lift && enabled ? -2 : 0,
                0,
              ),
              foregroundDecoration: _focus
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(widget.radius + 2),
                      border: Border.all(color: TC.berry, width: 2),
                    )
                  : null,
              child: ExcludeSemantics(
                excluding: widget.whole && widget.label != null,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fade + slide up on first appearance (the design's "rise").
class Rise extends StatefulWidget {
  const Rise({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final v = easeRise.transform(_c.value);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - v)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Springy scale-in (0.6 -> 1.12 -> 1).
class Pop extends StatefulWidget {
  const Pop({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends State<Pop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  Timer? _t;

  static final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.6, end: 1.12), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.12, end: 1.0), weight: 40),
  ]);

  @override
  void initState() {
    super.initState();
    _t = Timer(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Opacity(
        opacity: (_c.value / 0.6).clamp(0.0, 1.0),
        child: Transform.scale(scale: _scale.transform(_c.value), child: child),
      ),
      child: widget.child,
    );
  }
}

/// Thinklet mark: a thought bubble with a highlighter-yellow check. Ink
/// bubble on light, yellow bubble on dark.
class ThinkletLogo extends StatelessWidget {
  const ThinkletLogo({super.key, this.size = 30});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _LogoPainter(AppTheme.dark.value),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.dark);
  final bool dark;

  static const _violet = Color(0xFF6D4AFF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    canvas.drawRRect(
      RRect.fromLTRBR(6, 7, 58, 47, const Radius.circular(13)),
      Paint()..color = _violet,
    );
    canvas.drawPath(
      Path()
        ..moveTo(21, 26)
        ..lineTo(29, 34)
        ..lineTo(44, 17),
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(const Offset(14, 56), 5, Paint()..color = _violet);
  }

  @override
  bool shouldRepaint(covariant _LogoPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// Brand: logo + "Thinklet".
class Brand extends StatelessWidget {
  const Brand({super.key, this.web = false, this.title});
  final bool web;

  /// Phones: the page's name, beside the logo, instead of the app's.
  final String? title;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ThinkletLogo(size: web ? 26 : 24),
      const SizedBox(width: 8),
      if (title == null)
        Text('Thinklet', style: grotesk(size: web ? 22 : 20, spacing: -0.5))
      else
        // The app's name, small, over the page's name.
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Thinklet',
              style: inter(
                size: 11,
                height: 1.2,
                weight: FontWeight.w700,
                color: TC.muted,
              ),
            ),
            Text(title!, style: grotesk(size: 20, height: 1.2, spacing: -0.5)),
          ],
        ),
    ],
  );
}

/// A phone, also held sideways: it's wide then, but has hardly any height.
bool isPhone(BuildContext context) {
  final screen = MediaQuery.sizeOf(context);
  return screen.width < 700 || screen.width < 960 && screen.height < 500;
}

/// A short message at the bottom: above the phone's bar, or in the middle of
/// a wide screen. [action] is a button that runs [onAction]. [above]: how much
/// more room there must be under it on a phone.
void showMessage(
  BuildContext context,
  String text, {
  String? action,
  VoidCallback? onAction,
  double above = 0,
}) {
  final phone = isPhone(context);
  // The keyboard takes the bar's place.
  final bar = MediaQuery.viewInsetsOf(context).bottom > 0 ? 12.0 : 84.0;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        margin: phone ? EdgeInsets.fromLTRB(14, 0, 14, bar + above) : null,
        width: phone ? null : 440,
        duration: Duration(seconds: action == null ? 5 : 9),
        persist: false, // goes by itself, with a button too
        action: action == null
            ? null
            : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
}

/// Pulsing status dot.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color});
  final Color? color;
  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final k = 0.5 - 0.5 * math.cos(2 * math.pi * _c.value);
        return Opacity(
          opacity: 0.9 - 0.55 * k,
          child: Transform.scale(
            scale: 1 + 0.35 * k,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: widget.color ?? TC.berry,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Three dots that rise in a wave: the loader for lists and pages.
class Loader extends StatefulWidget {
  const Loader({super.key});
  @override
  State<Loader> createState() => _LoaderState();
}

class _LoaderState extends State<Loader> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SizedBox(
      width: 44,
      height: 20,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [for (var i = 0; i < 3; i++) _dot(i)],
        ),
      ),
    ),
  );

  Widget _dot(int i) {
    // Each dot is a little behind the one before it.
    final t = (_c.value - i * 0.16) % 1;
    final k = t < 0.5 ? math.sin(t * 2 * math.pi) : 0.0;
    return Transform.translate(
      offset: Offset(0, -6 * k),
      child: Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: TC.berry.withValues(alpha: 0.4 + 0.6 * k),
        ),
      ),
    );
  }
}

/// Placeholder cards, with a light sweeping across, while posts load.
class SkeletonCards extends StatefulWidget {
  const SkeletonCards({super.key, this.count = 3});
  final int count;
  @override
  State<SkeletonCards> createState() => _SkeletonCardsState();
}

class _SkeletonCardsState extends State<SkeletonCards>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          final x = -2 + 4 * _c.value;
          return LinearGradient(
            begin: Alignment(x - 1, -0.3),
            end: Alignment(x + 1, 0.3),
            colors: [TC.track, TC.line, TC.track],
          ).createShader(bounds);
        },
        child: child,
      ),
      child: Column(
        children: [
          for (var i = 0; i < widget.count; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border.all(color: TC.line),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _bar(34, 34, round: true),
                      const SizedBox(width: 10),
                      _bar(120, 12),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _bar(double.infinity, 12),
                  const SizedBox(height: 10),
                  FractionallySizedBox(
                    widthFactor: i.isEven ? 0.7 : 0.45,
                    child: _bar(double.infinity, 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  Widget _bar(double width, double height, {bool round = false}) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: TC.track,
      borderRadius: BorderRadius.circular(round ? height : 6),
    ),
  );
}

/// Glowing line that sweeps down the input while Claude is working.
class ScanLine extends StatefulWidget {
  const ScanLine({super.key, required this.top, required this.travel});
  final double top;
  final double travel;
  @override
  State<ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<ScanLine>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = Curves.easeInOut.transform(_c.value);
        final v = _c.value;
        final op = v < .12 ? v / .12 : (v > .88 ? (1 - v) / .12 : 1.0);
        return Positioned(
          left: 0,
          right: 0,
          top: widget.top + widget.travel * t,
          child: IgnorePointer(
            child: Opacity(
              opacity: op.clamp(0.0, 1.0),
              child: Container(
                height: 2,
                decoration: BoxDecoration(
                  color: TC.berry,
                  boxShadow: [
                    BoxShadow(
                      color: TC.berry.withValues(alpha: 0.4),
                      blurRadius: 18,
                      spreadRadius: 4,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Reveals [text] two characters at a time with a blinking caret.
class Typewriter extends StatefulWidget {
  const Typewriter({
    super.key,
    required this.text,
    required this.style,
    required this.caretColor,
    this.textDirection,
    this.animate = true,
  });
  final String text;
  final TextStyle style;
  final Color caretColor;
  final TextDirection? textDirection;

  /// False: show the whole text at once (it was already typed out before).
  final bool animate;

  @override
  State<Typewriter> createState() => _TypewriterState();
}

class _TypewriterState extends State<Typewriter> {
  Timer? _timer;
  int _shown = 0;
  bool _blinkOn = true;
  Timer? _blink;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _start();
    } else {
      _shown = widget.text.characters.length;
    }
  }

  @override
  void didUpdateWidget(covariant Typewriter old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _start();
  }

  void _start() {
    _timer?.cancel();
    _blink?.cancel();
    _shown = 0;
    _blinkOn = true;
    final total = widget.text.characters.length;
    _timer = Timer.periodic(const Duration(milliseconds: 18), (t) {
      setState(() => _shown = math.min(total, _shown + 2));
      if (_shown >= total) {
        t.cancel();
        _blink?.cancel();
      }
    });
    _blink = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() => _blinkOn = !_blinkOn),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _blink?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.text.characters.length;
    final typing = _shown < total;
    return SelectionArea(
      contextMenuBuilder: areaMenu,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: widget.text.characters.take(_shown).toString()),
            if (typing)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Opacity(
                  opacity: _blinkOn ? 1 : 0,
                  child: Container(
                    width: 2,
                    height: (widget.style.fontSize ?? 16) + 2,
                    margin: const EdgeInsets.only(left: 2),
                    color: widget.caretColor,
                  ),
                ),
              ),
          ],
        ),
        style: widget.style,
        textDirection: widget.textDirection,
        semanticsLabel: widget.text,
      ),
    );
  }
}

/// Small soft pill ("10 fixes", "Hindi"): tinted background, strong text.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.textColor});
  final String text;
  final Color? color; // background (default mint)
  final Color? textColor; // default mint's strong shade

  @override
  Widget build(BuildContext context) {
    return Pop(
      delay: const Duration(milliseconds: 200),
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: color ?? TC.mint,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            style: inter(
              size: 12,
              weight: FontWeight.w800,
              color: textColor ?? TC.mintD,
            ),
          ),
        ),
      ),
    );
  }
}

/// Chip button used for languages: plain muted text when idle, filled
/// with [activeColor] (a soft tint) and [activeText] when on.
class ChoiceChipButton extends StatelessWidget {
  const ChoiceChipButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.activeColor,
    this.activeText,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? activeColor;
  final Color? activeText;

  @override
  Widget build(BuildContext context) {
    final on = activeColor ?? TC.ink;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        label: label,
        radius: 22,
        lift: false,
        pressScale: 0.93,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? on : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: inter(
                size: 15,
                weight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? (activeText ?? TC.bg) : TC.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Which look a [PillButton] has.
enum PillStyle {
  primary, // berry, white text
  ink, // dark ink, light text
  tint, // soft berry tint, berry text
  outline, // card with a line
  plain, // card, no line
}

/// The design's button: icon + label in a round pill.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.style = PillStyle.primary,
    this.height = 48,
    this.enabled = true,
    this.semanticsLabel,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final PillStyle style;
  final double height;
  final bool enabled;
  final String? semanticsLabel;

  /// Working on it: a small spinner instead of the icon.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, line) = switch (style) {
      PillStyle.primary => (TC.fill, TC.onBerry, null),
      PillStyle.ink => (TC.fill, TC.onBerry, null),
      PillStyle.tint => (TC.berryT, TC.berryD, null),
      PillStyle.outline => (TC.card, TC.ink, TC.edge),
      PillStyle.plain => (TC.card, TC.ink, null),
    };
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Pressable(
        onTap: enabled ? onTap : null,
        label: semanticsLabel ?? label,
        radius: height / 2,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: height,
          padding: EdgeInsets.symmetric(horizontal: height < 40 ? 14 : 20),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(height / 2),
            border: line == null ? null : Border.all(color: line),
          ),
          // As wide as its label when free (the floating New note button);
          // fills the width when its parent sets one. Too narrow: the label
          // gets smaller.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                if (busy) ...[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  maxLines: 1,
                  style: inter(
                    size: height < 40 ? 13.5 : 15,
                    weight: FontWeight.w700,
                    color: fg,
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

/// Copy button that flips to "Copied" for 1.6 s. Defaults to the design's
/// accent Copy; [plain] is the quieter outlined version.
class CopyButton extends StatelessWidget {
  const CopyButton({
    super.key,
    required this.label,
    required this.copied,
    required this.onTap,
    this.height = 48,
    this.enabled = true,
    this.plain = false,
  });
  final String label;
  final bool copied;
  final VoidCallback onTap;
  final double height;
  final bool enabled;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final bg = plain ? TC.card : TC.fill;
    final fg = plain ? TC.ink : TC.onBerry;
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Pressable(
        onTap: enabled ? onTap : null,
        label: copied ? 'Copied' : label,
        radius: height / 2,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(height / 2),
            border: plain ? Border.all(color: TC.edge) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              copied
                  ? Pop(child: Icon(Icons.check_rounded, size: 18, color: fg))
                  : Icon(Icons.copy_rounded, size: 17, color: fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  copied ? 'Copied' : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(
                    size: height < 40 ? 13.5 : 15,
                    weight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Outline button ("Apply to text", "Retry").
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    required this.onTap,
    this.height = 48,
  });
  final String label;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) => PillButton(
    label: label,
    onTap: onTap,
    style: PillStyle.outline,
    height: height,
  );
}

/// 44 px icon button: a bare icon by default (the design's header
/// buttons); [filled] / [border] give it a card and a line.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.color,
    this.border = false,
    this.badge,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;
  final Color? color;
  final bool border;

  /// Small count in the corner (e.g. history entries).
  final int? badge;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: label,
      radius: 22,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? TC.card : Colors.transparent,
              border: border ? Border.all(color: TC.edge) : null,
            ),
            child: Icon(icon, size: 21, color: color ?? TC.ink),
          ),
          if (badge != null && badge! > 0)
            Positioned(top: 0, right: 0, child: CountBadge(badge!)),
        ],
      ),
    );
  }
}

/// Little berry count bubble ("3").
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: TC.berry,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: TC.bg, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: inter(size: 10, weight: FontWeight.w800, color: TC.onBerry),
      ),
    ),
  );
}

/// Light / dark switch: moon in light mode, sun in dark mode.
class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.dark.value;
    return Tooltip(
      message: dark ? 'Switch to light mode' : 'Switch to dark mode',
      child: RoundIconButton(
        filled: true,
        border: true,
        icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        label: dark ? 'Switch to light mode' : 'Switch to dark mode',
        onTap: AppTheme.toggle,
      ),
    );
  }
}

/// The card everything sits on: flat, round corners, a hairline rim.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.color,
    this.borderColor,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? TC.card,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == Colors.transparent
            ? null
            : Border.all(color: borderColor ?? TC.edge),
      ),
      child: child,
    );
  }
}

/// The design's 3D globe: a turning wire sphere with two orbits and four
/// letter tiles. All proportions and timings come from the design file.
class Globe extends StatefulWidget {
  const Globe({
    super.key,
    this.size = 104,
    this.busy = false,
    this.done = false,
  });
  final double size;

  /// Spins faster (while a line is being checked).
  final bool busy;

  /// A green tick at the corner.
  final bool done;

  @override
  State<Globe> createState() => _GlobeState();
}

class _GlobeState extends State<Globe> with SingleTickerProviderStateMixin {
  final _clock = ValueNotifier<_GlobeTime>((seconds: 0, turn: 0));
  late final Ticker _ticker;
  var _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _last).inMicroseconds / 1e6;
      _last = elapsed;
      _clock.value = (
        seconds: _clock.value.seconds + dt,
        // One turn takes 18 s, or 2.4 s while busy.
        turn: _clock.value.turn + dt / (widget.busy ? 2.4 : 18),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still for people who ask the system for less motion.
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _GlobePainter(_clock, AppTheme.dark.value),
              ),
            ),
          ),
          if (widget.done)
            Positioned(
              top: 0,
              right: 0,
              child: Pop(
                child: Container(
                  width: widget.size * 0.26,
                  height: widget.size * 0.26,
                  decoration: const BoxDecoration(
                    color: Color(0xFF16A36A),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: widget.size * 0.18,
                    color: const Color(0xFFFFFFFF),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

typedef _GlobeTime = ({double seconds, double turn});

/// A point in the globe's own space: x right, y down, z towards the viewer
/// (the same axes as CSS 3D).
typedef _P3 = ({double x, double y, double z});

_P3 _rx(_P3 p, double a) => (
  x: p.x,
  y: p.y * math.cos(a) - p.z * math.sin(a),
  z: p.y * math.sin(a) + p.z * math.cos(a),
);
_P3 _ry(_P3 p, double a) => (
  x: p.x * math.cos(a) + p.z * math.sin(a),
  y: p.y,
  z: -p.x * math.sin(a) + p.z * math.cos(a),
);
_P3 _rz(_P3 p, double a) => (
  x: p.x * math.cos(a) - p.y * math.sin(a),
  y: p.x * math.sin(a) + p.y * math.cos(a),
  z: p.z,
);

class _GlobePainter extends CustomPainter {
  _GlobePainter(this.clock, this.dark) : super(repaint: clock);
  final ValueNotifier<_GlobeTime> clock;
  final bool dark;

  static const _deg = math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final centre = Offset(s / 2, s / 2);
    final r = s * 0.34;
    final t = clock.value;

    final line = dark ? const Color(0x6BAAACFF) : const Color(0x6B6D4AFF);
    final arc = dark ? const Color(0xF2C9CBFF) : const Color(0xE66D4AFF);
    final glow = dark ? const Color(0xCC8E8CFF) : const Color(0x8C6D4AFF);
    final light = dark ? const Color(0xFFE4E5FF) : const Color(0xFF6D4AFF);

    // The soft ball behind the wires, its rim and its glowing middle.
    canvas.drawCircle(
      centre.translate(0, dark ? 0 : s * 0.05),
      r * 0.95,
      Paint()
        ..color = dark ? const Color(0x556E6CF5) : const Color(0x384B2BD6)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.07),
    );
    canvas.drawCircle(
      centre,
      r,
      Paint()..color = dark ? const Color(0xFF12132A) : const Color(0xFFEDEDFB),
    );
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = dark ? const Color(0x29AAACFF) : const Color(0x246D4AFF),
    );
    canvas.drawCircle(
      centre,
      s * 0.16,
      Paint()
        ..color = light.withValues(alpha: 0.22)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.07),
    );

    // Everything turns about the upright axis, then leans a little.
    final turn = t.turn * 2 * math.pi;
    _P3 world(_P3 p) => _rx(_rz(_ry(p, turn), 9 * _deg), -18 * _deg);
    double scale(_P3 p) => 4 * s / (4 * s - p.z); // perspective
    Offset screen(_P3 p) => centre + Offset(p.x, p.y) * scale(p);

    // Drawn back to front.
    final parts = <(double, void Function())>[];

    // Each ring is two paths, its far half and its near half: a few dozen
    // draw calls a frame instead of hundreds of separate lines.
    void ring(
      _P3 Function(double a) at,
      Color color,
      double width, {
      bool dashed = false,
    }) {
      const n = 48;
      final far = Path(), near = Path();
      var from = world(at(0));
      for (var i = 1; i <= n; i++) {
        final to = world(at(i / n * 2 * math.pi));
        if (!dashed || i.isOdd) {
          final p = screen(from), q = screen(to);
          (from.z + to.z < 0 ? far : near)
            ..moveTo(p.dx, p.dy)
            ..lineTo(q.dx, q.dy);
        }
        from = to;
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..color = color
        ..strokeWidth = math.max(0.6, width);
      // Far halves go behind everything; near ones over the far tiles.
      parts.add((double.negativeInfinity, () => canvas.drawPath(far, paint)));
      parts.add((0, () => canvas.drawPath(near, paint)));
    }

    void dot(_P3 local, double radius, double spread) {
      final p = world(local);
      final at = screen(p);
      final k = scale(p);
      parts.add((
        p.z,
        () {
          for (final (grow, alpha) in const [(1.0, 0.35), (2.0, 0.15)]) {
            canvas.drawCircle(
              at,
              (radius * (1 + grow * 0.45) + spread) * k,
              Paint()..color = glow.withValues(alpha: alpha),
            );
          }
          canvas.drawCircle(at, radius * k, Paint()..color = light);
        },
      ));
    }

    for (var i = 0; i < 6; i++) {
      ring(
        (a) =>
            _ry((x: r * math.cos(a), y: r * math.sin(a), z: 0), i * 30 * _deg),
        line,
        s * 0.0097,
      );
    }
    for (final (y, radius) in const [
      (0.288, 0.180),
      (0.170, 0.2945),
      (0.0, 0.340),
      (-0.170, 0.2945),
      (-0.288, 0.180),
    ]) {
      ring(
        (a) => (
          x: radius * s * math.cos(a),
          y: y * s,
          z: radius * s * math.sin(a),
        ),
        line,
        s * (y == 0 ? 0.0172 : 0.0097),
      );
    }
    for (final (lon, lat) in const [
      (20, -24),
      (95, 12),
      (170, -40),
      (250, 34),
      (310, -8),
      (280, -52),
    ]) {
      dot(_ry(_rx((x: 0, y: 0, z: r), lat * _deg), lon * _deg), s * 0.022, 0);
    }
    // Two tilted orbits, each carrying a light (7 s and 9 s a lap).
    for (final (ry, rx, lap) in [
      (35, 64, t.seconds / 7),
      (-50, 58, (t.seconds + 3) / 9),
    ]) {
      final orbit = s * 0.354;
      _P3 at(double a) => _ry(
        _rx((x: orbit * math.sin(a), y: -orbit * math.cos(a), z: 0), rx * _deg),
        ry * _deg,
      );
      ring(at, arc, s * 0.0141);
      dot(at(lap * 2 * math.pi), s * 0.029, s * 0.027);
    }
    ring(
      (a) => (x: s * 0.462 * math.cos(a), y: 0, z: s * 0.462 * math.sin(a)),
      line.withValues(alpha: line.a * 0.55),
      1,
      dashed: true,
    );

    // Letter tiles ride around the globe, always facing the viewer.
    for (final (glyph, lon, y) in const [
      ('A', 25, -0.160),
      ('文', 115, 0.100),
      ('अ', 205, -0.040),
      ('é', 295, 0.180),
    ]) {
      final ride = _ry((x: 0, y: 0, z: s * 0.462), lon * _deg);
      final p = world((x: ride.x, y: y * s, z: ride.z));
      final at = screen(p);
      final k = scale(p);
      parts.add((p.z, () => _tile(canvas, glyph, at, s * 0.17 * k)));
    }

    parts.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, draw) in parts) {
      draw();
    }
  }

  void _tile(Canvas canvas, String glyph, Offset at, double side) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(9 * _deg);
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: side, height: side * 0.95),
      Radius.circular(side * 0.3),
    );
    canvas.drawRRect(
      box.shift(Offset(0, side * 0.3)),
      Paint()
        ..color = const Color(0x4014163C)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.22),
    );
    canvas.drawRRect(
      box,
      Paint()..color = dark ? const Color(0xFF22243A) : const Color(0xFFFFFFFF),
    );
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = dark ? const Color(0x66AAACFF) : const Color(0x406D4AFF),
    );
    final text = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
          fontFamily: 'Manrope',
          fontSize: side * 0.53,
          fontWeight: FontWeight.w700,
          color: dark ? const Color(0xFFC9CBFF) : const Color(0xFF4B2BD6),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    text.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlobePainter old) => old.dark != dark;
}
