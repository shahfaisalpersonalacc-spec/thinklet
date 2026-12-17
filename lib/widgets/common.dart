import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../theme.dart';

/// No text-selection magnifier on the web. Flutter draws iOS's loupe itself
/// there, and on iPhone/iPad Safari that froze the page for seconds while
/// dragging the selection handles (flutter/flutter#145751). Selection, the
/// handles and the Copy menu still work; only the zoom bubble is gone.
const TextMagnifierConfiguration? webMagnifier = kIsWeb
    ? TextMagnifierConfiguration.disabled
    : null;

/// Button base: hover lift, press shrink, keyboard focus ring.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.label,
    this.radius = 16,
    this.lift = true,
    this.pressScale = 0.95,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? label;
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
              child: widget.child,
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

/// Thinklet mark: a purple thought bubble with a check and a peach dot.
/// Same colours in both themes, as in the design.
class ThinkletLogo extends StatelessWidget {
  const ThinkletLogo({super.key, this.size = 30});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const _LogoPainter()),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    canvas.drawRRect(
      RRect.fromLTRBR(6, 6, 58, 46, const Radius.circular(14)),
      Paint()..color = const Color(0xFF6F5CE6),
    );
    canvas.drawPath(
      Path()
        ..moveTo(21, 26)
        ..lineTo(29, 34)
        ..lineTo(44, 17),
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      const Offset(15, 55),
      5.5,
      Paint()..color = const Color(0xFFFFB59E),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Brand: logo + "Thinklet".
class Brand extends StatelessWidget {
  const Brand({super.key, this.web = false});
  final bool web;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ThinkletLogo(size: web ? 34 : 30),
      const SizedBox(width: 9),
      Text('Thinklet', style: grotesk(size: web ? 22 : 20, spacing: -0.3)),
    ],
  );
}

/// Three still dots used in empty/hint states.
class BobDots extends StatelessWidget {
  const BobDots({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = [TC.berry, TC.butterD, TC.line];
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: colors[i],
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
    );
  }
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
      magnifierConfiguration: webMagnifier,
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
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: color ?? TC.mint,
          borderRadius: BorderRadius.circular(12),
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

/// Round chip button used for languages and tones: card with a line when
/// idle, filled with [activeColor] (a soft tint) and [activeText] when on.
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
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? on : TC.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: selected ? on : TC.line, width: 1.5),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: inter(
                weight: FontWeight.w500,
                color: selected ? (activeText ?? TC.bg) : TC.ink,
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

/// The design's rounded button: icon + label, fully round ends.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.style = PillStyle.primary,
    this.height = 54,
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
      PillStyle.primary => (TC.berry, TC.onBerry, null),
      PillStyle.ink => (TC.ink, TC.bg, null),
      PillStyle.tint => (TC.berryT, TC.berryD, null),
      PillStyle.outline => (TC.card, TC.ink, TC.line),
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
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(height / 2),
            border: line == null ? null : Border.all(color: line, width: 1.5),
          ),
          // Shrinks to its label when free (the floating New note button);
          // fills the width when its parent sets one.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy) ...[
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: fg),
                ),
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(size: 15, weight: FontWeight.w800, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Copy button that flips to a filled "Copied" for 1.6 s. Defaults to the
/// design's soft berry Copy; [plain] is the quieter card version.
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
    final bg = copied ? TC.berry : (plain ? TC.card : TC.berryT);
    final fg = copied ? TC.onBerry : (plain ? TC.ink : TC.berryD);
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
                  style: inter(size: 15, weight: FontWeight.w800, color: fg),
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

/// 44 px round icon button: card with a line (the design's header buttons).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = true,
    this.color,
    this.border = true,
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
              border: border ? Border.all(color: TC.line, width: 1.5) : null,
            ),
            child: Icon(icon, size: 18, color: color ?? TC.ink),
          ),
          if (badge != null && badge! > 0)
            Positioned(top: -5, right: -5, child: CountBadge(badge!)),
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
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: TC.berry,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: inter(size: 11, weight: FontWeight.w800, color: TC.onBerry),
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
        icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        label: dark ? 'Switch to light mode' : 'Switch to dark mode',
        onTap: AppTheme.toggle,
      ),
    );
  }
}

/// Surface card used by result/tone panels: card, 1.5 px line, 22 radius.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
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
            : Border.all(color: borderColor ?? TC.line, width: 1.5),
      ),
      child: child,
    );
  }
}
