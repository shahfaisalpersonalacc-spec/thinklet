// The calendar: a month, a week or a day.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'page.dart';
import 'planner.dart';
import 'quick_add.dart';
import 'rows.dart';
import 'store.dart';
import 'time_grid.dart';
import 'ui.dart';

enum CalendarView {
  month('Month'),
  week('Week'),
  day('Day');

  const CalendarView(this.label);
  final String label;
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  static var _view = CalendarView.month; // stays while the app is open
  DateTime? _picked; // null: today, whenever that is
  DateTime get _day => _picked ?? _store.today;

  Planner get _planner => widget.planner;
  PlannerStore get _store => _planner.store;

  void _open(DateTime d, [CalendarView? view]) => setState(() {
    _picked = sameDay(d, _store.today) ? null : d;
    _view = view ?? _view;
  });

  void _move(int n) => _open(switch (_view) {
    CalendarView.month => () {
      final m = DateTime(_day.year, _day.month + n);
      return DateTime(m.year, m.month, math.min(_day.day, daysInMonth(m)));
    }(),
    CalendarView.week => addDays(_day, n * 7),
    CalendarView.day => addDays(_day, n),
  });

  /// "January 2027", "11 – 17 January", "Wednesday, 13 January".
  String get _title {
    final year = _day.year == _store.today.year ? '' : ' ${_day.year}';
    switch (_view) {
      case CalendarView.month:
        return '${monthName(_day)} ${_day.year}';
      case CalendarView.week:
        final a = weekStart(_day), b = addDays(a, 6);
        return a.month == b.month
            ? '${a.day} – ${b.day} ${monthName(b)}$year'
            : '${a.day} ${shortMonth(a)} – ${b.day} ${shortMonth(b)}$year';
      case CalendarView.day:
        return '${weekdayName(_day)}, ${_day.day} ${monthName(_day)}$year';
    }
  }

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (_) => LayoutBuilder(
      builder: (_, c) => c.maxWidth < 700 || isPhone(context)
          ? WithAdd(
              add: (
                label: 'Add a task or an event',
                onTap: () =>
                    quickAdd(context, _planner, day: _day, event: true),
              ),
              bottom: widget.bottom,
              child: _phone(pageSide(c.maxWidth)),
            )
          : _wide(c),
    ),
  );

  Widget _tabs({bool expand = false}) => PillTabs(
    value: _view,
    expand: expand,
    options: [for (final v in CalendarView.values) (v, v.label)],
    onPick: (v) => _open(_day, v),
  );

  Widget? _todayPill() => sameDay(_day, _store.today)
      ? null
      : SmallPill(label: 'Today', onTap: () => _open(_store.today));

  // ------------------------------------------------------------------ phones

  Widget _phone(double side) {
    final strip = WeekStrip(
      day: _day,
      today: _store.today,
      score: _store.scoreOn,
      marks: _store.marksOn,
      onPick: _open,
    );
    final day = _view == CalendarView.day;
    // On the phone's side, in one line: the hours need what height there is.
    final inLine = day && MediaQuery.sizeOf(context).height < 500;
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(side, 4, side, 12),
      child: Row(
        children: [
          Expanded(flex: 2, child: _tabs(expand: true)),
          if (_todayPill() case final pill?) ...[
            const SizedBox(width: 8),
            pill,
          ],
          if (inLine) ...[
            const SizedBox(width: 14),
            Expanded(flex: 3, child: strip),
          ],
        ],
      ),
    );
    if (day) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar,
          if (!inLine)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 10),
              child: strip,
            ),
          Expanded(
            child: SideSwipe(
              onSwipe: _move,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: TimeGrid(
                  key: ValueKey(_day),
                  planner: _planner,
                  days: [_day],
                  bottom: widget.bottom + WithAdd.room,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Expanded(
          child: PageScroll(
            name: 'calendar',
            store: _store,
            bottom: widget.bottom + WithAdd.room,
            builder: (_, width) {
              if (_view == CalendarView.week) {
                return CardColumn([
                  strip,
                  for (var i = 0; i < 7; i++)
                    _agenda(addDays(weekStart(_day), i)),
                ]);
              }
              final month = PanelCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: MonthPicker(
                  day: _day,
                  today: _store.today,
                  marks: _store.marksOn,
                  onPick: _open,
                ),
              );
              final agenda = _agenda(_day, add: true);
              return width < 640
                  ? CardColumn([month, agenda])
                  : CardColumns([
                      [month],
                      [agenda],
                    ]);
            },
          ),
        ),
      ],
    );
  }

  /// A day's events and tasks in a card.
  Widget _agenda(DateTime day, {bool add = false}) {
    final free = [..._store.tasksOn(day).where((t) => t.task.time == null)];
    final some =
        _store.eventsOn(day).isNotEmpty ||
        _store.tasksOn(day).any((t) => t.task.time != null);
    final label = dayLabel(day, _store.today);
    final date = '${day.day} ${monthName(day)}';
    return TitledCard(
      title: label.contains('${day.day} ')
          ? '${weekdayName(day)}, $date'
          : '$label, $date',
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      action: DotButton(
        icon: Icons.add_rounded,
        label: 'Add on ${weekdayName(day)}',
        size: 34,
        onTap: () => quickAdd(context, _planner, day: day),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (some) DayPath(planner: _planner, day: day),
          if (some && free.isNotEmpty) const SizedBox(height: 6),
          for (final t in free) TaskRow(planner: _planner, on: t),
          if (!some && free.isEmpty)
            add
                ? EmptyState(
                    title: 'Nothing planned',
                    text: 'Tap + to add a task or an event.',
                    size: 92,
                    mood: day.isBefore(_store.today) ? Mood.sleepy : Mood.calm,
                    color: 'sky',
                  )
                : Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Nothing planned',
                      style: inter(size: 13.5, color: TC.muted),
                    ),
                  ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ wide screens

  Widget _wide(BoxConstraints c) {
    final side = pageSide(c.maxWidth);
    final panel = c.maxWidth >= 980;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 2, side, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              DotButton(
                icon: Icons.chevron_left_rounded,
                label: 'Earlier',
                onTap: () => _move(-1),
              ),
              const SizedBox(width: 6),
              DotButton(
                icon: Icons.chevron_right_rounded,
                label: 'Later',
                onTap: () => _move(1),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        _title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: grotesk(size: 21),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ?_todayPill(),
                  ],
                ),
              ),
              _tabs(),
              const SizedBox(width: 10),
              PillButton(
                label: 'Event',
                icon: Icons.add_rounded,
                height: 40,
                semanticsLabel: 'New event',
                onTap: () => editEvent(context, _planner, day: _day),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: widget.bottom),
                    child: switch (_view) {
                      CalendarView.month => PanelCard(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                        child: _month(panel),
                      ),
                      _ => PanelCard(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 0),
                        child: TimeGrid(
                          key: ValueKey('$_view ${weekStart(_day)} $_day'),
                          planner: _planner,
                          days: _view == CalendarView.day
                              ? [_day]
                              : [
                                  for (var i = 0; i < 7; i++)
                                    addDays(weekStart(_day), i),
                                ],
                          onDay: (d) => _open(d, CalendarView.day),
                        ),
                      ),
                    },
                  ),
                ),
                if (panel && _view != CalendarView.week) ...[
                  const SizedBox(width: gap),
                  SizedBox(
                    width: 310,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: SingleChildScrollView(
                        padding: EdgeInsets.only(bottom: widget.bottom),
                        child: CardColumn([
                          if (_view == CalendarView.month)
                            _agenda(_day, add: true)
                          else ...[
                            PanelCard(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                10,
                              ),
                              child: MonthPicker(
                                day: _day,
                                today: _store.today,
                                marks: _store.marksOn,
                                onPick: _open,
                              ),
                            ),
                            _toPlace(),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Tasks without a time, to drag into the day.
  Widget _toPlace() {
    final tasks = [
      for (final t in _store.open)
        if (t.task.time == null &&
            (t.day == null ||
                sameDay(t.day!, _day) ||
                t.day!.isBefore(_store.today)))
          t,
    ];
    return TitledCard(
      title: 'Drag into the day',
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: tasks.isEmpty
          ? Text(
              'Tasks without a time show up here.',
              style: inter(size: 13.5, height: 1.45, color: TC.muted),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final t in tasks.take(12))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      height: 44,
                      child: DragItem(
                        data: Moved(t.task, t.day),
                        child: _loose(t),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _loose(TaskOn t) {
    final look = taskLook(t.task, _store);
    return Pressable(
      onTap: () => editTask(context, _planner, on: t),
      label: t.task.title,
      radius: 14,
      lift: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 0, 8, 0),
        decoration: BoxDecoration(
          color: Pastel.of(look.color).soft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Emoji(look.emoji, size: 16),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                t.task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(
                  size: 13.5,
                  weight: FontWeight.w600,
                  color: Pastel.ink,
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.drag_indicator_rounded,
              size: 17,
              color: Color(0x6617171F),
            ),
          ],
        ),
      ),
    );
  }

  Widget _month(bool panel) {
    final month = DateTime(_day.year, _day.month);
    final start = weekStart(month);
    final weeks = ((month.weekday - 1 + daysInMonth(month)) / 7).ceil();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              for (final d in weekdayNames)
                Expanded(
                  child: Text(
                    d.substring(0, 3),
                    textAlign: TextAlign.center,
                    style: inter(
                      size: 12,
                      weight: FontWeight.w600,
                      color: TC.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (var w = 0; w < weeks; w++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: _cell(addDays(start, w * 7 + i), month, panel),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(DateTime d, DateTime month, bool panel) {
    final inMonth = d.month == month.month;
    final on = sameDay(d, _day), now = sameDay(d, _store.today);
    final items = <PlanItem>[
      ..._store.eventsOn(d),
      for (final t in _store.tasksOn(d)) t.task,
    ];
    return DragTarget<Moved>(
      onAcceptWithDetails: (x) => x.data.drop(_store, d),
      builder: (_, over, _) => Semantics(
        selected: on,
        child: Pressable(
          // Beside the month there's room for the day; else it opens.
          onTap: () => _open(d, panel ? null : CalendarView.day),
          label:
              '${weekdayName(d)} ${d.day} ${monthName(d)}, '
              '${count(items.length, 'thing')}',
          whole: false,
          radius: 16,
          lift: false,
          pressScale: 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 3),
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: over.isNotEmpty
                  ? TC.accentTint
                  : inMonth
                  ? TC.bg
                  : TC.bg.withValues(alpha: .4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: on ? TC.accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: LayoutBuilder(
              builder: (_, c) {
                const line = ItemChip.height + 3;
                final room = ((c.maxHeight - 27) / line).floor();
                final fits = items.length <= room
                    ? items.length
                    : math.max(0, room - 1);
                // Only the date fits, like on a phone on its side.
                final low = c.maxHeight <= 40;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          height: 24,
                          constraints: const BoxConstraints(minWidth: 24),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: now ? TC.fill : null,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              '${d.day}',
                              style: inter(
                                size: 12.5,
                                weight: FontWeight.w700,
                                color: now
                                    ? TC.onBerry
                                    : inMonth
                                    ? TC.ink
                                    : TC.muted.withValues(alpha: .6),
                              ),
                            ),
                          ),
                        ),
                        if (low) ...[
                          const Spacer(),
                          DayDots(_store.marksOn(d), size: 6),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    for (final x in items.take(fits))
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: SizedBox(
                          height: ItemChip.height,
                          child: DragItem(
                            data: Moved(x, d),
                            child: ItemChip(planner: _planner, item: x, day: d),
                          ),
                        ),
                      ),
                    if (items.length > fits && !low)
                      Padding(
                        padding: const EdgeInsets.only(top: 3, left: 6),
                        child: Text(
                          fits == 0
                              ? count(items.length, 'thing')
                              : '+${items.length - fits} more',
                          maxLines: 1,
                          softWrap: false,
                          style: inter(
                            size: 11,
                            weight: FontWeight.w600,
                            color: TC.muted,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
