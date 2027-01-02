// The hours of one or more days, with tasks and events where they belong.
// They can be dragged to another time or day; a tap on an empty hour adds an
// event there.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

/// The nearest quarter of an hour, where things can be dropped.
int _quarter(num minutes) => ((minutes / 15).round() * 15).clamp(0, 1440 - 15);

/// A task or event on the move: from one of its days (null: it had none),
/// where it began at [start] (null: it was there without hours).
class Moved {
  const Moved(this.item, this.day, {this.start});
  final PlanItem item;
  final DateTime? day;
  final int? start;

  /// Puts it on [to]: at [time], or without hours ([anyTime]), or as it was.
  void drop(
    PlannerStore store,
    DateTime to, {
    int? time,
    bool anyTime = false,
  }) {
    final began = start;
    final asItWas =
        day != null &&
        sameDay(day!, to) &&
        switch (time) {
          null => !anyTime || began == null,
          _ => began != null && time == _quarter(began),
        };
    if (asItWas) return; // let go where it was picked up
    final undo = switch (item) {
      final Task t => store.moveTask(
        TaskOn(t, day),
        to,
        time: time,
        keepTime: time == null && !anyTime,
      ),
      final Event e => _dropEvent(store, e, to, time, anyTime),
      _ => null,
    };
    if (undo == null) return;
    store.say?.call(
      'Moved to ${midDayLabel(to, store.today)}'
      '${time == null ? '' : ', ${clock(time)}'}',
      action: 'Undo',
      onAction: undo,
    );
  }

  /// What was dragged can be a later part of it: then all of it moves as far.
  Undo? _dropEvent(
    PlannerStore store,
    Event e,
    DateTime to,
    int? time,
    bool anyTime,
  ) {
    final days = daysBetween(day!, to);
    final part = start == null
        ? null
        : e.partsOn(day!).where((p) => p.start == start).firstOrNull;
    final began = part?.began ?? e.beganFor(day!) ?? day!;
    final later = addDays(began, days);
    if (time != null && part != null) {
      final at = e.start! + days * 1440 + time - part.start;
      return store.moveEvent(
        e,
        began,
        addDays(began, (at / 1440).floor()),
        start: at % 1440,
      );
    }
    if (time != null && e.start == null && e.extraDays == 0) {
      return store.moveEvent(e, began, later, start: time);
    }
    if (anyTime && part != null) {
      final night = e.minutes < 1440;
      return store.moveEvent(e, began, night ? to : later, allDay: true);
    }
    // All day, or for days: only the day changes.
    return days == 0 ? null : store.moveEvent(e, began, later);
  }
}

/// Lets [child] be dragged: by a mouse right away, by a finger after holding
/// it, so that a swipe over it still scrolls.
class DragItem extends StatelessWidget {
  const DragItem({super.key, required this.data, required this.child});
  final Moved data;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final feedback = Builder(
      // As big as the child was when it was picked up.
      builder: (_) => SizedBox.fromSize(
        size: (context.findRenderObject()! as RenderBox).size,
        child: Transform.rotate(
          angle: -.02,
          child: Opacity(
            opacity: .92,
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
    final gone = Opacity(opacity: .3, child: child);
    return _FingerDrag(
      data: data,
      feedback: feedback,
      childWhenDragging: gone,
      child: _MouseDrag(
        data: data,
        feedback: feedback,
        childWhenDragging: gone,
        child: child,
      ),
    );
  }
}

class _MouseDrag extends Draggable<Moved> {
  const _MouseDrag({
    required super.data,
    required super.feedback,
    required super.childWhenDragging,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => _MouseDragRecognizer()..onStart = onStart;
}

/// Starts after a few pixels, so that a click with an unsteady hand stays one.
class _MouseDragRecognizer extends MultiDragGestureRecognizer {
  _MouseDragRecognizer()
    : super(
        debugOwner: null,
        supportedDevices: const {PointerDeviceKind.mouse},
      );

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MouseDragState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'mouse drag';
}

class _MouseDragState extends MultiDragPointerState {
  _MouseDragState(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > 5) resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

class _FingerDrag extends LongPressDraggable<Moved> {
  const _FingerDrag({
    required super.data,
    required super.feedback,
    required super.childWhenDragging,
    required super.child,
  }) : super(delay: const Duration(milliseconds: 320));

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => super.createRecognizer(onStart)
    ..supportedDevices = const {
      PointerDeviceKind.touch,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.unknown,
    };
}

/// A task or event as a small line, for a month's days and the all-day row.
class ItemChip extends StatelessWidget {
  const ItemChip({
    super.key,
    required this.planner,
    required this.item,
    required this.day,
  });
  final Planner planner;
  final PlanItem item;
  final DateTime day;

  static const height = 22.0;

  @override
  Widget build(BuildContext context) {
    final store = planner.store;
    final (title, color, time, done, VoidCallback open) = switch (item) {
      final Event e => (
        e.title,
        e.color,
        sameDay(e.beganFor(day) ?? day, day) ? e.hoursOn(day)?.start : null,
        false,
        () => editEvent(context, planner, event: e, day: day),
      ),
      final Task t => (
        t.title,
        taskLook(t, store).color,
        t.time,
        t.doneOn(day),
        () => editTask(context, planner, on: TaskOn(t, day)),
      ),
      _ => throw ArgumentError.value(item, 'item'),
    };
    final tone = Pastel.of(color);
    final isTask = item is Task;
    return Pressable(
      onTap: open,
      label: title,
      radius: 8,
      lift: false,
      pressScale: .98,
      child: Opacity(
        opacity: done ? .55 : 1,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: isTask ? TC.track : tone.soft,
            borderRadius: BorderRadius.circular(8),
          ),
          child: LayoutBuilder(
            builder: (_, c) => Row(
              children: [
                if (isTask)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: Icon(
                      done ? Icons.check_circle_rounded : Icons.circle_outlined,
                      size: 12,
                      color: tone.strong,
                    ),
                  ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style:
                        inter(
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: isTask ? TC.ink : Pastel.ink,
                        ).copyWith(
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                  ),
                ),
                if (time != null && c.maxWidth > 110)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      clock(time).replaceAll(' ', ''),
                      style: inter(
                        size: 10.5,
                        weight: FontWeight.w500,
                        color: isTask ? TC.muted : tone.muted,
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

class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.planner,
    required this.days,
    this.onDay,
    this.bottom = 0,
  });
  final Planner planner;
  final List<DateTime> days;
  final ValueChanged<DateTime>? onDay; // a day's heading was tapped
  final double bottom;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

const _hour = 56.0; // its height
const _gutter = 50.0;

class _TimeGridState extends State<TimeGrid> {
  late final _scroll = ScrollController(
    // Today from a bit before now, other days from the morning.
    initialScrollOffset:
        _hour *
        (widget.days.any((d) => sameDay(d, _store.today))
            ? (_store.minuteNow / 60 - 2).clamp(0, 14)
            : 7),
  );
  EdgeDraggingAutoScroller? _edge;

  PlannerStore get _store => widget.planner.store;
  bool get _week => widget.days.length > 1;

  @override
  void dispose() {
    _edge?.stopAutoScroll();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_week) _headings(),
      _allDay(),
      Divider(height: 1, thickness: 1, color: TC.line),
      Expanded(
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            controller: _scroll,
            padding: EdgeInsets.only(bottom: widget.bottom),
            child: Builder(
              builder: (context) {
                _edge ??= EdgeDraggingAutoScroller(
                  Scrollable.of(context),
                  velocityScalar: 30,
                );
                return SizedBox(
                  height: 24 * _hour,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: _gutter, child: _hours()),
                      for (final (i, d) in widget.days.indexed)
                        Expanded(
                          child: _DayHours(
                            key: ValueKey(d),
                            planner: widget.planner,
                            day: d,
                            edge: _edge!,
                            rule: i > 0,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ],
  );

  Widget _headings() => Padding(
    padding: const EdgeInsets.fromLTRB(_gutter, 4, 0, 8),
    child: Row(
      children: [
        for (final d in widget.days)
          Expanded(
            child: Pressable(
              onTap: () => widget.onDay?.call(d),
              label: '${weekdayName(d)} ${d.day} ${monthName(d)}',
              radius: 18,
              lift: false,
              child: ExcludeSemantics(
                child: Column(
                  children: [
                    Text(
                      shortWeekday(d),
                      style: inter(
                        size: 12,
                        weight: FontWeight.w600,
                        color: TC.muted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: sameDay(d, _store.today)
                            ? TC.fill
                            : Colors.transparent,
                      ),
                      child: Text(
                        '${d.day}',
                        style: inter(
                          size: 16,
                          weight: FontWeight.w800,
                          color: sameDay(d, _store.today) ? TC.onBerry : TC.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// What has no time, above the hours. It's also where a time is dropped.
  Widget _allDay() {
    final lists = [
      for (final d in widget.days)
        [
          for (final e in _store.eventsOn(d))
            if (e.hoursOn(d) == null) e,
          for (final t in _store.tasksOn(d))
            if (t.task.time == null) t.task,
        ],
    ];
    final most = _week ? 3 : 4;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 34),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _gutter,
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Text(
                  'Any time',
                  maxLines: 1,
                  softWrap: false,
                  style: inter(size: 10.5, color: TC.muted),
                ),
              ),
            ),
            for (final (i, d) in widget.days.indexed)
              Expanded(
                child: DragTarget<Moved>(
                  onAcceptWithDetails: (x) =>
                      x.data.drop(_store, d, anyTime: true),
                  builder: (_, over, _) => AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.fromLTRB(3, 5, 3, 5),
                    decoration: BoxDecoration(
                      color: over.isEmpty
                          ? TC.accentTint.withValues(alpha: 0)
                          : TC.accentTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (n, x) in lists[i].take(most).indexed)
                          Padding(
                            padding: EdgeInsets.only(top: n == 0 ? 0 : 3),
                            child: SizedBox(
                              height: ItemChip.height,
                              child: DragItem(
                                data: Moved(x, d),
                                child: ItemChip(
                                  planner: widget.planner,
                                  item: x,
                                  day: d,
                                ),
                              ),
                            ),
                          ),
                        if (lists[i].length > most)
                          Padding(
                            padding: const EdgeInsets.only(top: 3, left: 6),
                            child: Text(
                              '+${lists[i].length - most} more',
                              style: inter(
                                size: 11,
                                weight: FontWeight.w600,
                                color: TC.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hours() => Stack(
    clipBehavior: Clip.none,
    children: [
      for (var h = 1; h < 24; h++)
        Positioned(
          top: h * _hour - 8,
          left: 0,
          child: Text(
            clock(h * 60),
            style: inter(size: 11, weight: FontWeight.w500, color: TC.muted),
          ),
        ),
    ],
  );
}

/// One day's column.
class _DayHours extends StatefulWidget {
  const _DayHours({
    super.key,
    required this.planner,
    required this.day,
    required this.edge,
    required this.rule,
  });
  final Planner planner;
  final DateTime day;
  final EdgeDraggingAutoScroller edge;
  final bool rule; // a line at its left

  @override
  State<_DayHours> createState() => _DayHoursState();
}

typedef _Block = ({
  PlanItem item,
  DateTime day, // the one it began on
  int start,
  int end,
  String title,
  String more,
  String color,
  bool done,
});

class _DayHoursState extends State<_DayHours> {
  int? _over; // where what's being dragged would land

  PlannerStore get _store => widget.planner.store;
  DateTime get _day => widget.day;

  List<_Block> get _blocks => [
    for (final e in _store.eventsOn(_day))
      for (final p in e.partsOn(_day))
        (
          item: e,
          day: p.began,
          start: p.start,
          end: p.end,
          title: e.title,
          more: e.place,
          color: e.color,
          done: false,
        ),
    for (final t in _store.tasksOn(_day))
      if (t.task.time case final time?)
        (
          item: t.task,
          day: _day,
          start: time,
          end: math.min(time + (t.task.minutes ?? 30), 1440),
          title: t.task.title,
          more: _store.list(t.task.listId)?.name ?? '',
          color: taskLook(t.task, _store).color,
          done: t.done,
        ),
  ];

  /// Gives each block a lane, so that what overlaps sits side by side.
  static List<({_Block block, int lane, int lanes})> _lanes(List<_Block> all) {
    // A short one is drawn taller than it is, so it counts as that long.
    int end(_Block b) => math.max(b.end, b.start + 24);
    final blocks = [...all]
      ..sort(
        (a, b) => a.start != b.start
            ? a.start.compareTo(b.start)
            : end(b).compareTo(end(a)),
      );
    final out = <({_Block block, int lane, int lanes})>[];
    var group = <(_Block, int)>[];
    var ends = <int>[]; // per lane
    void close() {
      for (final (b, lane) in group) {
        out.add((block: b, lane: lane, lanes: ends.length));
      }
      group = [];
      ends = [];
    }

    for (final b in blocks) {
      if (ends.isNotEmpty && ends.every((e) => e <= b.start)) close();
      var lane = ends.indexWhere((e) => e <= b.start);
      if (lane < 0) {
        lane = ends.length;
        ends.add(0);
      }
      ends[lane] = end(b);
      group.add((b, lane));
    }
    close();
    return out;
  }

  int _minuteAt(Offset global) {
    final box = context.findRenderObject()! as RenderBox;
    return _quarter(box.globalToLocal(global).dy / _hour * 60);
  }

  @override
  Widget build(BuildContext context) {
    final isToday = sameDay(_day, _store.today);
    return DragTarget<Moved>(
      onMove: (x) {
        widget.edge.startAutoScrollIfNecessary(x.offset & const Size(60, 56));
        final at = _minuteAt(x.offset);
        if (at != _over) setState(() => _over = at);
      },
      onLeave: (_) => setState(() => _over = null),
      onAcceptWithDetails: (x) {
        widget.edge.stopAutoScroll();
        final at = _minuteAt(x.offset);
        setState(() => _over = null);
        x.data.drop(_store, _day, time: at);
      },
      builder: (_, over, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final at = (d.localPosition.dy / _hour * 2).floor() * 30;
          editEvent(
            context,
            widget.planner,
            day: _day,
            start: eventHours(_day, at, 60),
          );
        },
        child: CustomPaint(
          painter: _LinesPainter(TC.line, rule: widget.rule),
          child: LayoutBuilder(
            builder: (_, c) => Stack(
              clipBehavior: Clip.none,
              children: [
                for (final x in _lanes(_blocks))
                  Positioned(
                    top: x.block.start / 60 * _hour + 1,
                    left: 3 + x.lane * (c.maxWidth - 6) / x.lanes,
                    width: (c.maxWidth - 6) / x.lanes - 2,
                    height:
                        math.max(
                          (x.block.end - x.block.start) / 60 * _hour,
                          24,
                        ) -
                        2,
                    child: DragItem(
                      key: ValueKey((x.block.item.id, x.block.day)),
                      data: Moved(x.block.item, _day, start: x.block.start),
                      child: _block(x.block),
                    ),
                  ),
                if (_over case final at? when over.isNotEmpty)
                  // The line is where it lands, the time above what's dragged.
                  Positioned(
                    top: at / 60 * _hour - 31,
                    left: 2,
                    right: 2,
                    child: IgnorePointer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: TC.fill,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: Text(
                                clock(at),
                                style: inter(
                                  size: 11.5,
                                  weight: FontWeight.w700,
                                  color: TC.onBerry,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(height: 2, color: TC.fill),
                        ],
                      ),
                    ),
                  ),
                if (isToday)
                  Positioned(
                    top: _store.minuteNow / 60 * _hour - 5,
                    left: -5,
                    right: 0,
                    child: IgnorePointer(
                      child: Row(
                        children: [
                          CircleAvatar(radius: 5, backgroundColor: TC.danger),
                          Expanded(
                            child: Container(height: 2, color: TC.danger),
                          ),
                        ],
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

  Widget _block(_Block b) {
    final now =
        !b.done &&
        sameDay(_day, _store.today) &&
        b.start <= _store.minuteNow &&
        b.end > _store.minuteNow;
    final tone = Pastel.of(b.color);
    final fg = now ? NightCard.text : Pastel.ink;
    final item = b.item;
    return Pressable(
      onTap: () => switch (item) {
        final Event e => editEvent(
          context,
          widget.planner,
          event: e,
          day: b.day,
        ),
        final Task t => editTask(context, widget.planner, on: TaskOn(t, _day)),
        _ => null,
      },
      label: '${b.title}, ${clockSpan(b.start, b.end)}',
      whole: false,
      radius: 12,
      lift: false,
      pressScale: .985,
      child: Opacity(
        opacity: b.done ? .55 : 1,
        child: LayoutBuilder(
          builder: (_, c) {
            final low = c.maxHeight < 40;
            final tick = item is Task && c.maxWidth > 90;
            final style = inter(
              size: 12.5,
              height: 1.25,
              weight: FontWeight.w700,
              color: fg,
            );
            // All of the title comes first, then the time if it still fits.
            const line = 12.5 * 1.25;
            final room = c.maxHeight - (low ? 6 : 12);
            final text = TextPainter(
              text: TextSpan(text: b.title, style: style),
              textDirection: TextDirection.ltr,
              maxLines: 3,
            )..layout(maxWidth: math.max(10, c.maxWidth - (tick ? 40 : 15)));
            final needs = text.computeLineMetrics().length;
            text.dispose();
            final lines = math.max(1, math.min(needs, room ~/ line));
            final withTime = room >= lines * line + 16;
            return Container(
              clipBehavior: Clip.hardEdge,
              padding: EdgeInsets.fromLTRB(9, low ? 2 : 6, 4, low ? 2 : 4),
              decoration: BoxDecoration(
                color: now ? NightCard.color : tone.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: now ? NightCard.color : TC.card,
                  width: 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: low
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: low
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          Text(
                            b.title,
                            maxLines: lines,
                            overflow: TextOverflow.ellipsis,
                            style: style.copyWith(
                              decoration: b.done
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: fg,
                            ),
                          ),
                          if (withTime)
                            Text(
                              [
                                clockSpan(b.start, b.end),
                                if (b.more.isNotEmpty) b.more,
                              ].join(' · '),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              style: inter(
                                size: 11,
                                height: 1.45,
                                color: now ? NightCard.muted : tone.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (tick)
                    Pressable(
                      onTap: () => _store.toggle(TaskOn(item, _day)),
                      label: b.done
                          ? 'Mark ${b.title} as not done'
                          : 'Mark ${b.title} as done',
                      radius: 10,
                      lift: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          b.done
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          size: 17,
                          color: fg,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A line for every hour.
class _LinesPainter extends CustomPainter {
  const _LinesPainter(this.color, {required this.rule});
  final Color color;
  final bool rule;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var h = 1; h < 24; h++) {
      final y = h * _hour;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    if (rule) canvas.drawLine(Offset.zero, Offset(0, size.height), p);
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      old.color != color || old.rule != rule;
}
