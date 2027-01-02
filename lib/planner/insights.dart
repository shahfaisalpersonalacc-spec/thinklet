// Insights: how the last days went, in numbers and charts.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shell.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'charts.dart';
import 'format.dart';
import 'models.dart';
import 'page.dart';
import 'planner.dart';
import 'store.dart';
import 'think.dart';
import 'ui.dart';

class InsightsPage extends StatefulWidget {
  const InsightsPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

/// What got done in the [n] days up to [last].
class _Past {
  _Past(PlannerStore store, DateTime last, this.n)
    : first = addDays(last, 1 - n) {
    final done = <String, int>{}, minutes = <String, int>{};
    for (final t in store.doneSince(first)) {
      final key = dayKey(store.doneDay(t));
      done[key] = (done[key] ?? 0) + 1;
    }
    for (final s in store.sessions) {
      final key = dayKey(s.day);
      minutes[key] = (minutes[key] ?? 0) + s.minutes;
    }
    for (var i = 0; i < n; i++) {
      final key = dayKey(day(i));
      tasks.add(done[key] ?? 0);
      focus.add(minutes[key] ?? 0);
      habits.add(store.allHabits.where((h) => h.doneOn(day(i))).length);
    }
    for (final h in store.habits) {
      final s = h.score(first, last, store.today);
      kept = (done: kept.done + s.done, of: kept.of + s.of);
    }
  }

  final int n;
  final DateTime first;
  final tasks = <int>[], habits = <int>[], focus = <int>[]; // for each day
  Score kept = (done: 0, of: 0); // the habits that were planned

  DateTime day(int i) => addDays(first, i);

  bool get isEmpty => [...tasks, ...habits, ...focus].every((v) => v == 0);
}

int _sum(List<int> values) => values.fold(0, (a, b) => a + b);

/// The place of the highest value; null when there's nothing.
int? _highest(List<int> values) {
  final most = values.fold(0, math.max);
  return most == 0 ? null : values.indexOf(most);
}

class _InsightsPageState extends State<InsightsPage> {
  static int _n = 7; // stays while other pages are open

  static const _spans = [(7, 'Week'), (30, 'Month'), (91, '3 months')];

  Planner get _planner => widget.planner;
  PlannerStore get _store => _planner.store;

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (context) {
      final now = _Past(_store, _store.today, _n);
      final before = _Past(_store, addDays(_store.today, -_n), _n);
      return PageScroll(
        name: 'insights',
        store: _store,
        bottom: widget.bottom,
        builder: (_, width) {
          final narrow = width < 600;
          final tabs = PillTabs(
            value: _n,
            options: _spans,
            expand: narrow,
            onPick: (n) => setState(() => _n = n),
          );
          if (now.isEmpty) {
            return CardColumn([
              narrow
                  ? tabs
                  : Align(alignment: Alignment.centerLeft, child: tabs),
              PanelCard(
                child: EmptyState(
                  title: 'Nothing to look back on yet',
                  text:
                      'Tick off a task, a habit or a focus session, and your '
                      'numbers show up here.',
                  prop: Prop.flag,
                  color: 'sky',
                  size: 150,
                  action: PillButton(
                    label: 'Go to today',
                    icon: Icons.arrow_forward_rounded,
                    onTap: () => _planner.go(AppTab.today),
                  ),
                ),
              ),
            ]);
          }
          final tasks = _tasks(now), focus = _focus(now), every = _everyDay();
          final best = _best(now), habits = _habits(now), lists = _lists(now);
          return CardColumn([
            if (narrow)
              tabs
            else
              Row(
                children: [
                  tabs,
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Compared with the ${_n == 91
                          ? '3 months'
                          : _n == 30
                          ? 'month'
                          : 'week'} before',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(size: 13, color: TC.muted),
                    ),
                  ),
                ],
              ),
            CardGrid(
              width: width,
              min: 136,
              max: 4,
              children: _numbers(now, before),
            ),
            if (width < 820)
              CardColumn([?best, tasks, ?habits, focus, every, ?lists])
            else
              CardColumns(
                [
                  [tasks, focus, every],
                  [?best, ?habits, ?lists],
                ],
                shares: const [3, 2],
              ),
          ]);
        },
      );
    },
  );

  // ---------------------------------------------------------------- numbers

  List<Widget> _numbers(_Past now, _Past before) {
    /// In percent; null when there's nothing to compare with.
    int? change(int a, int b) => b == 0 ? null : ((a - b) / b * 100).round();
    final tasks = _sum(now.tasks), focus = _sum(now.focus);
    final streak = _store.streak;
    return [
      _Number(
        value: '$tasks',
        label: 'Tasks done',
        emoji: '✅',
        color: 'mint',
        deco: Deco.blocks,
        change: change(tasks, _sum(before.tasks)),
      ),
      _Number(
        value: now.kept.of == 0 ? '–' : '${now.kept.percent}%',
        label: 'Habits kept',
        emoji: '🌱',
        color: 'butter',
        deco: Deco.petals,
        change: now.kept.of == 0 || before.kept.of == 0
            ? null
            : now.kept.percent - before.kept.percent,
        unit: ' points',
      ),
      _Number(
        value: length(focus),
        label: 'Focus time',
        emoji: '⏳',
        color: 'lilac',
        deco: Deco.rings,
        change: change(focus, _sum(before.focus)),
      ),
      _Number(
        value: '$streak',
        label: 'Days in a row',
        emoji: '🔥',
        color: 'peach',
        deco: Deco.hills,
      ),
    ];
  }

  // ----------------------------------------------------------------- charts

  /// [days] as a chart's bars: each day, or whole weeks when there are many.
  ColumnChart _chart(
    _Past past,
    List<int> days, {
    required String Function(int value) tell,
    required String color,
    required String idle,
    bool minutes = false,
  }) {
    final weeks = past.n > 31;
    final values = weeks
        ? [
            for (var i = 0; i < days.length; i += 7)
              _sum(days.sublist(i, i + 7)),
          ]
        : days;
    final today = _store.today;
    String under(DateTime d) => '${d.day} ${shortMonth(d)}'; // no room for more
    String when(int i) => weeks
        ? '${shortDate(past.day(i * 7), today)} – '
              '${shortDate(past.day(i * 7 + 6), today)}'
        : '${shortWeekday(past.day(i))} ${shortDate(past.day(i), today)}';
    return ColumnChart(
      values: values,
      label: (i) => past.n == 7
          ? shortWeekday(past.day(i))
          : weeks
          ? (i % 3 == 0 ? under(past.day(i * 7)) : null)
          : (i % 7 == 1 ? under(past.day(i)) : null),
      tip: (i) => '${when(i)}: ${tell(values[i])}',
      idle: idle,
      color: color,
      highlight: _highest(values),
      unit: minutes ? shortLength : (v) => '$v',
      top: minutes ? minutesTop(values.fold(0, math.max)) : null,
    );
  }

  Widget _tasks(_Past past) => TitledCard(
    title: 'Tasks done',
    action: TextLink('As a table', onTap: () => _table(past)),
    child: _chart(
      past,
      past.tasks,
      tell: (v) => count(v, 'task'),
      color: 'mint',
      idle: past.n > 31 ? 'Each week' : 'Each day',
    ),
  );

  Widget _focus(_Past past) => TitledCard(
    title: 'Focus time',
    child: _sum(past.focus) == 0
        ? DashedBox(
            text: 'No focus sessions yet. Start one?',
            icon: Icons.timer_outlined,
            height: 72,
            onTap: () => _planner.go(AppTab.focus),
          )
        : _chart(
            past,
            past.focus,
            tell: length,
            color: 'lilac',
            idle: past.n > 31 ? 'Each week' : 'Each day',
            minutes: true,
          ),
  );

  /// Half a year of days, by how much got done.
  Widget _everyDay() {
    const weeks = 26;
    final past = _Past(_store, _store.today, weeks * 7);
    int at(DateTime d) => daysBetween(past.first, d);
    final all = [
      for (var i = 0; i < past.n; i++)
        past.tasks[i] + past.habits[i] + (past.focus[i] / 25).round(),
    ];
    // One very full day shouldn't make the others look empty.
    final some = [...all.where((v) => v > 0)]..sort();
    final most = math.max(4, some.isEmpty ? 0 : some[some.length * 9 ~/ 10]);
    return TitledCard(
      title: 'Every day',
      child: Heatmap(
        today: _store.today,
        color: 'lilac',
        maxWeeks: weeks,
        share: (d) => at(d) < 0 ? 0 : all[at(d)] / most,
        tip: (d) {
          final i = at(d);
          final parts = [
            if (past.tasks[i] > 0) count(past.tasks[i], 'task'),
            if (past.habits[i] > 0) count(past.habits[i], 'habit'),
            if (past.focus[i] > 0) '${length(past.focus[i])} of focus',
          ];
          return '${shortWeekday(d)} ${shortDate(d, _store.today)}: '
              '${parts.isEmpty ? 'a day off' : parts.join(', ')}';
        },
        idle: isTouch ? 'Tap a day to read it' : 'Point at a day to read it',
      ),
    );
  }

  Widget? _habits(_Past past) {
    final rows = [
      for (final h in _store.habits)
        if (h.score(past.first, _store.today, _store.today) case final s
            when s.of > 0)
          (
            emoji: h.emoji,
            name: h.name,
            share: s.share,
            value: '${s.percent}%',
          ),
    ]..sort((a, b) => b.share.compareTo(a.share));
    if (rows.isEmpty) return null;
    return TitledCard(
      title: 'Habits kept',
      action: TextLink('Habits', onTap: () => _planner.go(AppTab.habits)),
      child: BarList(rows: rows, color: 'butter'),
    );
  }

  Widget? _lists(_Past past) {
    if (_store.lists.isEmpty) return null;
    final counts = <String?, int>{};
    for (final t in _store.doneSince(past.first)) {
      final list = _store.list(t.task.listId)?.id;
      counts[list] = (counts[list] ?? 0) + 1;
    }
    if (counts.isEmpty || counts.keys.every((k) => k == null)) return null;
    final most = counts.values.fold(0, math.max);
    final order = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return TitledCard(
      title: 'Where the tasks were',
      child: BarList(
        color: 'sky',
        rows: [
          for (final MapEntry(:key, :value) in order)
            (
              emoji: _store.list(key)?.emoji ?? '📌',
              name: _store.list(key)?.name ?? 'No list',
              share: value / most,
              value: '$value',
            ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- best day

  Widget? _best(_Past past) {
    final i = _highest(past.tasks);
    if (i == null) return null;
    final tone = Pastel.of('lilac');
    final favourite = past.n == 7 ? null : _favourite(past);
    return NightCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your best day',
                  style: inter(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: NightCard.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  dayLabel(past.day(i), _store.today),
                  style: grotesk(size: 21, height: 1.25, color: NightCard.text),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    '${count(past.tasks[i], 'task')} done.',
                    if (favourite != null)
                      'You get the most done on ${favourite}s.',
                  ].join(' '),
                  style: inter(
                    size: 13.5,
                    height: 1.45,
                    color: NightCard.muted,
                  ),
                ),
                if (_planner.ai != null) ...[
                  const SizedBox(height: 12),
                  Pressable(
                    onTap: () => lookBack(context, _planner, _n),
                    label: 'Look back with Thinklet',
                    radius: 18,
                    lift: false,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.fromLTRB(11, 0, 15, 0),
                      decoration: BoxDecoration(
                        color: tone.vivid,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              size: 17,
                              color: Pastel.ink,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Look back with Thinklet',
                              style: inter(
                                size: 13,
                                weight: FontWeight.w700,
                                color: Pastel.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Mascot(size: 108, mood: Mood.party, prop: Prop.flag),
        ],
      ),
    );
  }

  /// The weekday with the most tasks done, when one stands out.
  String? _favourite(_Past past) {
    final sums = List.filled(7, 0);
    for (final (i, v) in past.tasks.indexed) {
      sums[past.day(i).weekday - 1] += v;
    }
    final order = [...sums]..sort();
    return order[6] >= 4 && order[6] > order[5]
        ? weekdayNames[sums.indexOf(order[6])]
        : null;
  }

  // ------------------------------------------------------------------ table

  Future<void> _table(_Past past) => openSheet<void>(
    context,
    width: 520,
    builder: (_) {
      TableRow row(List<String> cells, {bool head = false}) => TableRow(
        children: [
          for (final (i, c) in cells.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                c,
                textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                style: inter(
                  size: 13.5,
                  weight: head ? FontWeight.w700 : FontWeight.w400,
                  color: head || i == 0 ? TC.muted : TC.ink,
                ),
              ),
            ),
        ],
      );
      return SheetBody(
        title: 'Day by day',
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1.5)},
          border: TableBorder(horizontalInside: BorderSide(color: TC.line)),
          children: [
            row(['Day', 'Tasks', 'Habits', 'Focus'], head: true),
            for (var i = past.n - 1; i >= 0; i--)
              row([
                '${shortWeekday(past.day(i))} '
                    '${shortDate(past.day(i), _store.today)}',
                '${past.tasks[i]}',
                '${past.habits[i]}',
                past.focus[i] == 0 ? '–' : length(past.focus[i]),
              ]),
          ],
        ),
      );
    },
  );
}

/// A number on a coloured tile, with how it changed.
class _Number extends StatelessWidget {
  const _Number({
    required this.value,
    required this.label,
    required this.emoji,
    required this.color,
    required this.deco,
    this.change,
    this.unit = '%',
  });
  final String value, label, emoji, color, unit;
  final Deco deco;
  final int? change; // null: nothing to compare with

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of(color);
    final up = (change ?? 0) >= 0;
    final diff = change == null || change == 0 ? null : '${change!.abs()}$unit';
    return Semantics(
      label: [
        '$label: $value',
        if (diff != null) '$diff ${up ? 'more' : 'less'} than before',
      ].join(', '),
      excludeSemantics: true,
      child: Container(
        height: 132,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(22),
        ),
        child: CustomPaint(
          painter: DecoPainter(deco, tone.vivid.withValues(alpha: .38)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 13, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Emoji(emoji, size: 15),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(
                          size: 13,
                          weight: FontWeight.w600,
                          color: tone.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: grotesk(size: 30, height: 1.15, color: Pastel.ink),
                  ),
                ),
                const SizedBox(height: 7),
                SizedBox(
                  height: 24,
                  child: diff == null
                      ? null
                      : Container(
                          padding: const EdgeInsets.fromLTRB(6, 0, 9, 0),
                          decoration: BoxDecoration(
                            color: const Color(0xA6FFFFFF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                up
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                size: 14,
                                color: Pastel.ink,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                diff,
                                style: inter(
                                  size: 12,
                                  weight: FontWeight.w700,
                                  color: Pastel.ink,
                                ),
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
}
