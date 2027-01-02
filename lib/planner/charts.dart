// The planner's charts. Each has one colour; the day under the finger or the
// mouse is spelled out in words below it.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'format.dart';
import 'models.dart';

/// The line under a chart: what's pointed at, or [idle].
class _Caption extends StatelessWidget {
  const _Caption(this.text, this.idle, {this.trailing});
  final String? text;
  final String idle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 22,
    child: Row(
      children: [
        Expanded(
          child: Text(
            text ?? idle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: inter(
              size: 12.5,
              weight: text == null ? FontWeight.w400 : FontWeight.w600,
              color: text == null ? TC.muted : TC.ink,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Calls [at] with the place under the mouse or finger, and null when it has
/// gone.
class _Pointer extends StatelessWidget {
  const _Pointer({required this.at, required this.child});
  final ValueChanged<Offset?> at;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (e) => at(e.localPosition),
    onExit: (_) => at(null),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) => at(d.localPosition),
      onHorizontalDragUpdate: (d) => at(d.localPosition),
      child: child,
    ),
  );
}

/// Weeks beside each other, a square for each day: the darker (on black: the
/// lighter), the more.
class Heatmap extends StatefulWidget {
  const Heatmap({
    super.key,
    required this.today,
    required this.color,
    required this.share,
    required this.tip,
    this.idle = 'Less to more, day by day',
    this.maxWeeks = 26,
  });
  final DateTime today;
  final String color;
  final double Function(DateTime) share; // 0 to 1
  final String Function(DateTime) tip;
  final String idle;
  final int maxWeeks;

  @override
  State<Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<Heatmap> {
  DateTime? _at;

  static const _left = 32.0, _top = 18.0, _space = 3.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) {
      final room = c.maxWidth - _left;
      final weeks = (room / (15 + _space)).floor().clamp(4, widget.maxWeeks);
      final box = math.min((room + _space) / weeks - _space, 22.0);
      final first = addDays(weekStart(widget.today), -7 * (weeks - 1));
      DateTime? dayAt(Offset p) {
        final w = ((p.dx - _left) / (box + _space)).floor();
        final d = ((p.dy - _top) / (box + _space)).floor();
        if (w < 0 || w >= weeks || d < 0 || d > 6) return null;
        final day = addDays(first, w * 7 + d);
        return day.isAfter(widget.today) ? null : day;
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Pointer(
            at: (p) {
              final day = p == null ? null : dayAt(p);
              if (day != _at) setState(() => _at = day);
            },
            child: Semantics(
              label: 'A square for each day of the last $weeks weeks',
              child: CustomPaint(
                size: Size(c.maxWidth, _top + 7 * (box + _space) - _space),
                painter: _HeatPainter(
                  first: first,
                  weeks: weeks,
                  box: box,
                  today: widget.today,
                  at: _at,
                  share: widget.share,
                  strong: Pastel.of(widget.color).strong,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Caption(
            _at == null ? null : widget.tip(_at!),
            widget.idle,
            trailing: Row(
              children: [
                for (var i = 0; i <= 4; i++)
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(left: 3),
                    decoration: BoxDecoration(
                      color: _HeatPainter.tint(
                        i / 4,
                        Pastel.of(widget.color).strong,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _HeatPainter extends CustomPainter {
  _HeatPainter({
    required this.first,
    required this.weeks,
    required this.box,
    required this.today,
    required this.at,
    required this.share,
    required this.strong,
  });
  final DateTime first, today;
  final DateTime? at;
  final int weeks;
  final double box;
  final double Function(DateTime) share;
  final Color strong;

  /// One colour in five steps.
  static Color tint(double share, Color strong) => share <= 0
      ? TC.track
      : Color.lerp(TC.card, strong, .25 * (share.clamp(0, 1) * 4).ceil())!;

  static void _write(Canvas canvas, String text, Offset at) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: inter(size: 11, color: TC.muted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, at);
    p.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = _HeatmapState._left, top = _HeatmapState._top;
    final step = box + _HeatmapState._space;
    for (final (i, name) in const [(0, 'Mon'), (2, 'Wed'), (4, 'Fri')]) {
      _write(canvas, name, Offset(0, top + i * step + (box - 14) / 2));
    }
    var named = -3;
    for (var w = 0; w < weeks; w++) {
      final monday = addDays(first, w * 7);
      // A month's name over the first week that begins in it.
      if (monday.day <= 7 && w - named >= 3) {
        _write(canvas, shortMonth(monday), Offset(left + w * step, 0));
        named = w;
      }
      for (var d = 0; d < 7; d++) {
        final day = addDays(monday, d);
        if (day.isAfter(today)) break;
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(left + w * step, top + d * step, box, box),
          Radius.circular(box * .28),
        );
        canvas.drawRRect(r, Paint()..color = tint(share(day), strong));
        if (at != null && sameDay(day, at!)) {
          canvas.drawRRect(
            r.inflate(1),
            Paint()
              ..color = TC.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter old) => true;
}

/// Minutes at the side of a chart: "30m", "1.5h".
String shortLength(int minutes) => minutes == 0
    ? '0'
    : minutes < 60
    ? '${minutes}m'
    : '${minutes % 60 == 0 ? minutes ~/ 60 : (minutes / 60).toStringAsFixed(1)}h';

/// Where a scale of minutes ends: on an hour, and so is its half.
int minutesTop(int most) => const [
  30, 60, 120, 240, 360, 480, 600, 720, //
].firstWhere((t) => t >= most, orElse: () => 1440);

/// Upright bars from a shared floor: one value per day, or per week.
class ColumnChart extends StatefulWidget {
  const ColumnChart({
    super.key,
    required this.values,
    required this.label,
    required this.tip,
    required this.color,
    required this.idle,
    this.unit = _plain,
    this.height = 170,
    this.highlight,
    this.top,
  });
  final List<int> values;
  final String? Function(int i) label; // under a bar; null: none
  final String Function(int i) tip;
  final String color;
  final String idle;
  final String Function(int value) unit; // for the numbers at the side
  final double height;
  final int? highlight; // drawn stronger than the others
  final int? top; // where the scale ends; null: a round number that fits

  static String _plain(int v) => '$v';

  @override
  State<ColumnChart> createState() => _ColumnChartState();
}

class _ColumnChartState extends State<ColumnChart> {
  int? _at;

  @override
  void didUpdateWidget(ColumnChart old) {
    super.didUpdateWidget(old);
    // Other bars now: the one pointed at is gone.
    if (old.values.length != widget.values.length) _at = null;
  }

  /// A round number at or above [max], that halves well.
  static int _ceiling(int max) {
    for (var ten = 1; ; ten *= 10) {
      for (final n in [2, 4, 6, 8, 10]) {
        if (n * ten >= max) return n * ten;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = widget.top ?? _ceiling(widget.values.fold(0, math.max));
    // It grows with a card that's higher than it needs to be.
    return LayoutBuilder(
      builder: (_, c) =>
          _build(top, math.max(widget.height, math.min(c.minHeight - 30, 560))),
    );
  }

  Widget _build(int top, double height) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (_, c) {
            final plot = c.maxWidth - _ColumnPainter.left;
            return _Pointer(
              at: (p) {
                final i = p == null
                    ? null
                    : ((p.dx - _ColumnPainter.left) /
                              plot *
                              widget.values.length)
                          .floor();
                final on = i == null || i < 0 || i >= widget.values.length
                    ? null
                    : i;
                if (on != _at) setState(() => _at = on);
              },
              child: Semantics(
                label: [
                  for (var i = 0; i < widget.values.length; i++)
                    if (widget.values[i] > 0) widget.tip(i),
                ].join('. '),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: easeRise,
                  builder: (_, grown, _) => CustomPaint(
                    size: Size(c.maxWidth, height),
                    painter: _ColumnPainter(
                      values: widget.values,
                      top: top,
                      label: widget.label,
                      unit: widget.unit,
                      color: Pastel.of(widget.color).vivid,
                      at: _at ?? widget.highlight,
                      dim: (_at ?? widget.highlight) != null,
                      grown: grown,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        _Caption(_at == null ? null : widget.tip(_at!), widget.idle),
      ],
    );
  }
}

class _ColumnPainter extends CustomPainter {
  _ColumnPainter({
    required this.values,
    required this.top,
    required this.label,
    required this.unit,
    required this.color,
    required this.at,
    required this.dim,
    required this.grown,
  });
  final List<int> values;
  final int top;
  final String? Function(int) label;
  final String Function(int) unit;
  final Color color;
  final int? at;
  final bool dim;
  final double grown;

  static const left = 38.0, _under = 20.0, _over = 8.0;

  void _write(Canvas canvas, String text, Offset at, {bool middle = false}) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: inter(size: 11, color: TC.muted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, middle ? at - Offset(p.width / 2, 0) : at);
    p.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final floor = size.height - _under;
    final high = floor - _over;
    final line = Paint()
      ..color = TC.line
      ..strokeWidth = 1;
    for (final (v, share) in [(0, 0.0), (top ~/ 2, .5), (top, 1.0)]) {
      final y = floor - high * share;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), line);
      _write(canvas, unit(v), Offset(0, y - 7));
    }
    final step = (size.width - left) / values.length;
    // Thin enough to keep apart, and never more than a finger wide.
    final width = math.min(math.max(step - 2, step * .62), 24.0);
    for (final (i, v) in values.indexed) {
      final x = left + step * (i + .5);
      if (label(i) case final text?) {
        _write(canvas, text, Offset(x, floor + 5), middle: true);
      }
      final edge = Radius.circular(math.min(width / 2, 6));
      // A faint place for each bar: a chart with few of them isn't a blank.
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(x - width / 2, _over, x + width / 2, floor),
          topLeft: edge,
          topRight: edge,
        ),
        Paint()..color = TC.line.withValues(alpha: TC.line.a * .5),
      );
      if (v <= 0) continue;
      final h = math.max(high * v / top * grown, 2.0);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(x - width / 2, floor - h, x + width / 2, floor),
          topLeft: edge,
          topRight: edge,
        ),
        Paint()..color = dim && i != at ? color.withValues(alpha: .45) : color,
      );
    }
  }

  @override
  bool shouldRepaint(_ColumnPainter old) => true;
}

/// Names with a bar each, longest first, and the number written out.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.rows, required this.color});

  /// A name with its emoji, its share (0 to 1) and the number to write.
  final List<({String emoji, String name, double share, String value})> rows;
  final String color;

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of(color);
    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${r.emoji}  ${r.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 14, weight: FontWeight.w500),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      r.value,
                      style: inter(size: 13.5, weight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  height: 8,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: TC.track,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: r.share.clamp(0, 1)),
                    duration: const Duration(milliseconds: 500),
                    curve: easeRise,
                    builder: (_, v, _) => FractionallySizedBox(
                      widthFactor: v,
                      child: Container(
                        decoration: BoxDecoration(
                          color: tone.vivid,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A small number with what it is under it.
class Figure extends StatelessWidget {
  const Figure(this.value, this.label, {super.key, this.color});
  final String value, label;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(value, style: grotesk(size: 21, height: 1.2, color: color)),
      ),
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: inter(size: 12.5, color: TC.muted),
      ),
    ],
  );
}
