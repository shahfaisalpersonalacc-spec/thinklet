// The planner's drawings, made in code: the mascot (Thinklet's thought
// bubble with a face), the shapes on tiles, hatching, and rings.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

// ------------------------------------------------------------------- mascot

/// How the mascot feels about the day so far.
enum Mood { sleepy, calm, happy, party }

/// What it's holding or wearing.
enum Prop { none, headphones, pencil, flag }

/// Thinklet's thought bubble, alive: it blinks, sways, and throws its arms up
/// when everything is done. After a while it rests, so that an open page
/// doesn't keep the device busy; the mouse wakes it. Still when the system
/// asks for less motion.
class Mascot extends StatefulWidget {
  const Mascot({
    super.key,
    this.size = 160,
    this.mood = Mood.happy,
    this.prop = Prop.none,
    this.color = 'lilac',
  });

  final double size;
  final Mood mood;
  final Prop prop;
  final String color;

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _move();
  }

  @override
  void didUpdateWidget(Mascot old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood || old.prop != widget.prop) _move();
  }

  void _move() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(count: 3);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: MouseRegion(
      opaque: false,
      onEnter: (_) => _move(),
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _MascotPainter(
            _c,
            widget.mood,
            widget.prop,
            Pastel.of(widget.color),
          ),
        ),
      ),
    ),
  );
}

class _MascotPainter extends CustomPainter {
  _MascotPainter(this.t, this.mood, this.prop, this.tone) : super(repaint: t);
  final Animation<double> t;
  final Mood mood;
  final Prop prop;
  final Pastel tone;

  static const _ink = Pastel.ink;
  static const _violet = Color(0xFF7B5BFF);
  static const _violetDeep = Color(0xFF5B3DE0);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200); // drawn on a 200 x 200 page
    final turn = t.value * 2 * math.pi;
    final bob = math.sin(turn) * (mood == Mood.sleepy ? 1.5 : 3);

    // Its shadow on the ground gets smaller as it rises.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(102, 182),
        width: 92 + bob * 2,
        height: 11,
      ),
      Paint()..color = _ink.withValues(alpha: .13),
    );
    canvas.save();
    canvas.translate(0, bob);

    final limb = Paint()
      ..color = _violetDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    // Legs and shoes.
    for (final x in [84.0, 120.0]) {
      canvas.drawLine(Offset(x, 146), Offset(x, 166), limb);
      canvas.drawRRect(
        RRect.fromLTRBR(x - 9, 163, x + 15, 177, const Radius.circular(8)),
        Paint()..color = _ink,
      );
    }
    _arms(canvas, limb, turn);

    // The body, with its little thought dot, and a lighter top edge.
    final body = RRect.fromLTRBR(42, 50, 162, 152, const Radius.circular(40));
    canvas.drawRRect(body, Paint()..color = _violet);
    canvas.save();
    canvas.clipRRect(body);
    canvas.drawOval(
      const Rect.fromLTRB(30, 30, 176, 100),
      Paint()..color = const Color(0x24FFFFFF),
    );
    canvas.drawCircle(
      const Offset(150, 146),
      34,
      Paint()..color = _violetDeep.withValues(alpha: .35),
    );
    canvas.restore();
    canvas.drawCircle(const Offset(40, 152), 9, Paint()..color = _violet);
    canvas.drawCircle(const Offset(27, 166), 5, Paint()..color = _violet);

    _sprout(canvas, turn);
    // The face's panel.
    canvas.drawRRect(
      RRect.fromLTRBR(58, 70, 146, 128, const Radius.circular(26)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    _face(canvas);
    _extras(canvas, turn);
    canvas.restore();
  }

  void _arms(Canvas canvas, Paint limb, double turn) {
    final wave = math.sin(turn * 2) * 5;
    final (left, right) = switch (mood) {
      Mood.party => (Offset(20, 62 + wave), Offset(184, 62 - wave)),
      Mood.happy => (const Offset(26, 128), Offset(184, 74 + wave)),
      Mood.calm => (const Offset(26, 130), const Offset(178, 130)),
      Mood.sleepy => (const Offset(32, 142), const Offset(172, 142)),
    };
    for (final (from, to) in [
      (const Offset(50, 112), left),
      (const Offset(154, 112), right),
    ]) {
      final bend = Offset((from.dx + to.dx) / 2, math.max(from.dy, to.dy) + 6);
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..quadraticBezierTo(bend.dx, bend.dy, to.dx, to.dy),
        limb,
      );
      canvas.drawCircle(to, 8.5, Paint()..color = tone.vivid);
    }
  }

  /// Two leaves on its head.
  void _sprout(Canvas canvas, double turn) {
    canvas.save();
    canvas.translate(102, 50);
    canvas.rotate(math.sin(turn) * .07);
    canvas.drawLine(
      Offset.zero,
      const Offset(0, -16),
      Paint()
        ..color = const Color(0xFF2BA86B)
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
    final leaf = Path()
      ..moveTo(0, -15)
      ..quadraticBezierTo(4, -36, 27, -33)
      ..quadraticBezierTo(24, -12, 0, -15);
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF43C984));
    canvas.scale(-.8, .8);
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF7FE0AC));
    canvas.restore();
  }

  void _face(Canvas canvas) {
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    // Blinks twice each round.
    final v = t.value;
    final shut = (v > .46 && v < .49) || (v > .93 && v < .96);
    for (final x in [82.0, 122.0]) {
      switch (mood) {
        case Mood.sleepy:
          canvas.drawArc(
            Rect.fromCenter(center: Offset(x, 92), width: 17, height: 12),
            .2,
            math.pi - .4,
            false,
            line,
          );
        case Mood.party:
          canvas.drawArc(
            Rect.fromCenter(center: Offset(x, 98), width: 18, height: 18),
            math.pi + .3,
            math.pi - .6,
            false,
            line,
          );
        case _ when shut:
          canvas.drawLine(Offset(x - 7, 95), Offset(x + 7, 95), line);
        case _:
          canvas.drawOval(
            Rect.fromCenter(center: Offset(x, 94), width: 13, height: 17),
            Paint()..color = _ink,
          );
          canvas.drawCircle(
            Offset(x + 2.5, 90.5),
            2.6,
            Paint()..color = const Color(0xFFFFFFFF),
          );
      }
      // Cheeks.
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + (x < 100 ? -9 : 9), 108),
          width: 13,
          height: 8,
        ),
        Paint()..color = const Color(0x59FF7FA8),
      );
    }
    switch (mood) {
      case Mood.sleepy:
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(102, 112),
            width: 9,
            height: 7 + math.sin(t.value * 2 * math.pi) * 2,
          ),
          Paint()..color = _ink,
        );
      case Mood.calm:
        canvas.drawArc(
          Rect.fromCenter(
            center: const Offset(102, 105),
            width: 20,
            height: 12,
          ),
          .3,
          math.pi - .6,
          false,
          line,
        );
      case Mood.happy || Mood.party:
        final mouth = Path()
          ..moveTo(89, 105)
          ..quadraticBezierTo(102, 109, 115, 105)
          ..quadraticBezierTo(112, 121, 102, 121)
          ..quadraticBezierTo(92, 121, 89, 105)
          ..close();
        canvas.drawPath(mouth, Paint()..color = _ink);
        canvas.save();
        canvas.clipPath(mouth);
        canvas.drawOval(
          const Rect.fromLTRB(93, 114, 111, 126),
          Paint()..color = const Color(0xFFFF7FA8),
        );
        canvas.restore();
    }
  }

  void _extras(Canvas canvas, double turn) {
    switch (prop) {
      case Prop.none:
        break;
      case Prop.headphones:
        canvas.drawArc(
          const Rect.fromLTRB(38, 36, 166, 150),
          math.pi + .12,
          math.pi - .24,
          false,
          Paint()
            ..color = _ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..strokeCap = StrokeCap.round,
        );
        for (final x in [32.0, 154.0]) {
          canvas.drawRRect(
            RRect.fromLTRBR(x, 82, x + 18, 118, const Radius.circular(9)),
            Paint()..color = tone.vivid,
          );
          canvas.drawRRect(
            RRect.fromLTRBR(x, 82, x + 18, 118, const Radius.circular(9)),
            Paint()
              ..color = _ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4,
          );
        }
      case Prop.pencil:
        canvas.save();
        canvas.translate(184, mood == Mood.happy ? 70 : 126);
        canvas.rotate(.5 + math.sin(turn * 2) * .06);
        canvas.drawRRect(
          RRect.fromLTRBR(-6, -34, 6, 14, const Radius.circular(3)),
          Paint()..color = const Color(0xFFFFC94D),
        );
        canvas.drawRect(
          const Rect.fromLTRB(-6, -34, 6, -26),
          Paint()..color = const Color(0xFFFF8ABB),
        );
        canvas.drawPath(
          Path()
            ..moveTo(-6, 14)
            ..lineTo(6, 14)
            ..lineTo(0, 26)
            ..close(),
          Paint()..color = _ink,
        );
        canvas.restore();
      case Prop.flag:
        final at = mood == Mood.party ? 58.0 : 72.0;
        canvas.drawLine(
          Offset(184, at + 14),
          Offset(184, at - 48),
          Paint()
            ..color = _ink
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
        final flap = math.sin(turn * 2) * 3;
        canvas.drawPath(
          Path()
            ..moveTo(184, at - 48)
            ..quadraticBezierTo(170, at - 54 + flap, 152, at - 42)
            ..lineTo(184, at - 24)
            ..close(),
          Paint()..color = const Color(0xFFFF8ABB),
        );
    }
    if (mood == Mood.party) {
      const colors = [
        Color(0xFFFFC94D), Color(0xFFFF8ABB), Color(0xFF7CC0FF), //
        Color(0xFF7FDDA5), Color(0xFFFFA36E),
      ];
      for (var i = 0; i < 12; i++) {
        final fall = (t.value + i * .083) % 1;
        final x = 14 + (i * 53) % 176 + math.sin(turn + i) * 5;
        canvas.save();
        canvas.translate(x.toDouble(), 6 + fall * 150);
        canvas.rotate(turn * 2 + i);
        canvas.drawRRect(
          RRect.fromLTRBR(-4, -2.5, 4, 2.5, const Radius.circular(1.5)),
          Paint()..color = colors[i % 5].withValues(alpha: 1 - fall * fall),
        );
        canvas.restore();
      }
    }
    if (mood == Mood.sleepy) {
      for (var i = 0; i < 3; i++) {
        final rise = (t.value + i / 3) % 1;
        final text = TextPainter(
          text: TextSpan(
            text: 'z',
            style: TextStyle(
              fontFamily: 'Manrope',
              fontWeight: FontWeight.w800,
              fontSize: 13 + 9 * rise,
              color: _ink.withValues(alpha: .55 * (1 - rise)),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, Offset(150 + rise * 24, 48 - rise * 40));
        text.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.mood != mood || old.prop != prop || old.tone != tone;
}

// ------------------------------------------------------------- tile shapes

/// The shape in a tile's corner.
enum Deco { burst, blocks, petals, waves, hills, rings }

/// Paints [deco] in the lower right of whatever it's behind.
class DecoPainter extends CustomPainter {
  const DecoPainter(this.deco, this.color);
  final Deco deco;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final w = size.width, h = size.height;
    final r = math.min(w, h * 1.2);
    switch (deco) {
      case Deco.burst:
        final centre = Offset(w * .86, h * .86);
        final path = Path();
        for (var i = 0; i <= 26; i++) {
          final a = i * math.pi / 13 - .2;
          final far = i.isEven ? r * .62 : r * .3;
          final at = centre + Offset(math.cos(a), math.sin(a)) * far;
          i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
        }
        canvas.drawPath(path..close(), p);
      case Deco.blocks:
        final s = r * .27;
        for (final (x, y) in [(1, 3), (2, 2), (2, 3), (3, 1), (3, 2), (3, 3)]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(w - s * (4 - x), h - s * (4 - y), s + .5, s + .5),
              Radius.circular((x + y) % 3 == 0 ? s * .5 : s * .12),
            ),
            p,
          );
        }
      case Deco.petals:
        canvas.translate(w * .84, h * .8);
        for (var i = 0; i < 7; i++) {
          canvas.rotate(2 * math.pi / 7);
          canvas.drawOval(
            Rect.fromLTRB(-r * .13, -r * .56, r * .13, -r * .06),
            p,
          );
        }
      case Deco.waves:
        for (var i = 0; i < 3; i++) {
          final y = h * (.62 + i * .15);
          final path = Path()..moveTo(w * .25 + i * 12, h + 2);
          path.quadraticBezierTo(w * .5, y - h * .18, w * .74, y + h * .03);
          path.quadraticBezierTo(w * .9, y + h * .12, w + 2, y - h * .1);
          path
            ..lineTo(w + 2, h + 2)
            ..close();
          canvas.drawPath(
            path,
            Paint()..color = color.withValues(alpha: color.a * (.4 + .3 * i)),
          );
        }
      case Deco.hills:
        canvas.drawCircle(Offset(w * .84, h * .42), r * .12, p);
        canvas.drawPath(
          Path()
            ..moveTo(w * .28, h + 2)
            ..lineTo(w * .62, h * .5)
            ..lineTo(w + 2, h + 2)
            ..close(),
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(w * .58, h + 2)
            ..lineTo(w * .86, h * .64)
            ..lineTo(w + 20, h + 2)
            ..close(),
          p,
        );
      case Deco.rings:
        for (var i = 1; i < 4; i++) {
          canvas.drawCircle(
            Offset(w * .88, h * .9),
            r * .2 * i,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * .07,
          );
        }
    }
  }

  @override
  bool shouldRepaint(DecoPainter old) => old.deco != deco || old.color != color;
}

/// Soft circles around a middle, behind the mascot.
class HaloPainter extends CustomPainter {
  const HaloPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2;
    for (final (share, alpha) in [(1.0, .35), (.78, .5), (.56, .8)]) {
      canvas.drawCircle(
        size.center(Offset.zero),
        r * share,
        Paint()..color = color.withValues(alpha: color.a * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(HaloPainter old) => old.color != color;
}

// --------------------------------------------------------- hatching and rings

/// Slanted lines: the part that's still to do.
class HatchPainter extends CustomPainter {
  const HatchPainter(this.color, {this.gap = 7});
  final Color color;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6;
    for (var x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(HatchPainter old) => old.color != color || old.gap != gap;
}

/// A dashed line round a box, for an empty place.
class DashPainter extends CustomPainter {
  const DashPainter(this.color, {this.radius = 22});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          Radius.circular(radius),
        ),
      );
    for (final m in path.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 11) {
        canvas.drawPath(m.extractPath(at, at + 6), p);
      }
    }
  }

  @override
  bool shouldRepaint(DashPainter old) =>
      old.color != color || old.radius != radius;
}

/// A round progress line that grows to [share], with [child] in the middle.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.share,
    required this.color,
    this.size = 44,
    this.stroke = 4,
    this.track,
    this.child,
  });

  final double share; // 0 to 1
  final Color color;
  final double size, stroke;
  final Color? track;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: share.clamp(0, 1)),
    duration: const Duration(milliseconds: 600),
    curve: easeRise,
    builder: (_, v, child) => CustomPaint(
      painter: _RingPainter(v, color, track ?? TC.track, stroke),
      child: child,
    ),
    child: SizedBox.square(
      dimension: size,
      child: Center(child: child),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.share, this.color, this.track, this.stroke);
  final double share, stroke;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(box, 0, 2 * math.pi, false, p..color = track);
    if (share > 0) {
      canvas.drawArc(
        box,
        -math.pi / 2,
        2 * math.pi * share,
        false,
        p..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.stroke != stroke;
}
