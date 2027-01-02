// Habits: today's, this week's dots, rows of done days, and every habit's own
// history.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'charts.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'page.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

class HabitsPage extends StatelessWidget {
  const HabitsPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  PlannerStore get _store => planner.store;

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (context) => PageScroll(
      name: 'habits',
      store: _store,
      bottom: bottom,
      add: (label: 'New habit', onTap: () => editHabit(context, planner)),
      builder: (_, width) {
        final habits = _store.habits;
        final today = _store.today;
        final now = [...habits.where((h) => h.isOn(today))];
        final resting = [...habits.where((h) => !h.isOn(today))];
        final paused = [..._store.allHabits.where((h) => h.archived)];
        final beside = hasSide(width);
        final ideas = habits.length < 5 || beside
            ? _ideas(context, rows: beside)
            : null;
        final own = beside ? width - 340 - gap : width;
        final cards = [
          if (habits.isEmpty)
            PanelCard(
              child: EmptyState(
                title: 'Small things, every day',
                text:
                    'Pick one habit to start with. Tick it each day and watch '
                    'the row grow.',
                mood: Mood.happy,
                color: 'mint',
                size: 150,
                action: PillButton(
                  label: 'New habit',
                  icon: Icons.add_rounded,
                  onTap: () => editHabit(context, planner),
                ),
              ),
            )
          else
            _tiles(habits),
          if (now.isNotEmpty)
            CardGrid(
              width: own,
              min: 310,
              max: 4,
              lastWide: true,
              children: [
                for (final h in now) HabitCard(planner: planner, habit: h),
                DashedBox(
                  text: 'New habit',
                  height: null,
                  radius: 24,
                  onTap: () => editHabit(context, planner),
                ),
              ],
            ),
          if (resting.isNotEmpty) ...[
            _heading('Not today'),
            CardGrid(
              width: own,
              min: 310,
              max: 4,
              children: [
                for (final h in resting) HabitCard(planner: planner, habit: h),
              ],
            ),
          ],
          if (now.isEmpty && habits.isNotEmpty)
            DashedBox(
              text: 'New habit',
              radius: 22,
              onTap: () => editHabit(context, planner),
            ),
          if (width >= 700 && habits.isNotEmpty) Grow(child: _lately()),
        ];
        final more = [?ideas, if (paused.isNotEmpty) _paused(paused)];
        return beside && more.isNotEmpty
            ? CardColumns([cards, more], fixed: const [null, 340])
            : CardColumn([...cards, ...more]);
      },
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
    child: Semantics(header: true, child: Text(text, style: grotesk(size: 18))),
  );

  Widget _tiles(List<Habit> habits) {
    final today = _store.today;
    final now = [...habits.where((h) => h.isOn(today))];
    final done = now.where((h) => h.doneOn(today)).length;
    final best = habits.fold(0, (n, h) => math.max(n, h.streak(today)));
    var all = (done: 0, of: 0);
    for (final h in habits) {
      final s = h.score(addDays(today, -29), today, today);
      all = (done: all.done + s.done, of: all.of + s.of);
    }
    return Row(
      children: [
        for (final (i, tile) in [
          StatTile(
            value: '$done/${now.length}',
            label: 'Done today',
            emoji: '🌱',
            color: 'mint',
            deco: Deco.petals,
            share: now.isEmpty ? 0 : done / now.length,
          ),
          StatTile(
            value: count(best, 'day'),
            label: 'Longest row',
            emoji: '🔥',
            color: 'peach',
            deco: Deco.hills,
          ),
          StatTile(
            value: all.of == 0 ? '–' : '${all.percent}%',
            label: 'Last 30 days',
            emoji: '📈',
            color: 'sky',
            deco: Deco.waves,
            share: all.share,
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: tile),
        ],
      ],
    );
  }

  /// How many habits were kept on each of the last days.
  Widget _lately() {
    const n = 21;
    final first = addDays(_store.today, 1 - n);
    final days = [
      for (var i = 0; i < n; i++)
        _store.allHabits.where((h) => h.doneOn(addDays(first, i))).length,
    ];
    String day(int i) =>
        '${shortWeekday(addDays(first, i))} '
        '${shortDate(addDays(first, i), _store.today)}';
    return TitledCard(
      title: 'The last three weeks',
      child: ColumnChart(
        values: days,
        label: (i) => '${addDays(first, i).day}',
        tip: (i) => '${day(i)}: ${count(days[i], 'habit')} kept',
        idle: 'Habits kept each day',
        color: 'mint',
        highlight: n - 1,
      ),
    );
  }

  /// [rows]: under each other, where there's the height for it.
  Widget? _ideas(BuildContext context, {required bool rows}) {
    final have = {
      for (final h in _store.allHabits) h.name.trim().toLowerCase(),
    };
    final ideas = [
      for (final x in habitIdeas)
        if (!have.contains((x['name'] as String).toLowerCase())) x,
    ];
    if (ideas.isEmpty) return null;
    if (rows) {
      return TitledCard(
        title: 'Ideas',
        child: IdeaRows([
          for (final x in ideas.take(9))
            (
              name: x['name'] as String,
              emoji: x['emoji'] as String,
              color: x['color'] as String,
              onTap: () => editHabit(context, planner, start: x),
            ),
        ]),
      );
    }
    return TitledCard(
      title: 'Ideas',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final x in ideas)
            SmallPill(
              label: x['name'] as String,
              emoji: x['emoji'] as String,
              onTap: () => editHabit(context, planner, start: x),
            ),
        ],
      ),
    );
  }

  Widget _paused(List<Habit> habits) => TitledCard(
    title: 'Paused',
    child: Column(
      children: [
        for (final h in habits)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                EmojiTile(h.emoji, color: h.color, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    h.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(size: 15, color: TC.muted),
                  ),
                ),
                TextLink(
                  'Start again',
                  onTap: () => _store.change(h.id, {'archived': null}),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// "Every day", "Mon, Wed, Fri".
String _when(Habit h) => h.days.isEmpty || h.days.length == 7
    ? 'Every day'
    : h.days.map((d) => weekdayNames[d - 1].substring(0, 3)).join(', ');

/// One habit: today's tick or count, the week, and how it's going.
class HabitCard extends StatelessWidget {
  const HabitCard({super.key, required this.planner, required this.habit});
  final Planner planner;
  final Habit habit;

  PlannerStore get _store => planner.store;

  @override
  Widget build(BuildContext context) {
    final h = habit, today = _store.today;
    final tone = Pastel.of(h.color);
    final n = h.countOn(today), done = h.doneOn(today), on = h.isOn(today);
    final counts = h.target > 1;
    final streak = h.streak(today);
    final month = h.score(addDays(today, -29), today, today);
    return Pressable(
      onTap: () => showHabit(context, planner, h.id),
      label: 'Open ${h.name}',
      whole: false,
      radius: 24,
      lift: false,
      pressScale: .99,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0x99FFFFFF),
                  ),
                  child: Emoji(h.emoji, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: grotesk(
                          size: 16.5,
                          height: 1.3,
                          color: Pastel.ink,
                        ),
                      ),
                      Text(
                        counts
                            ? '$n of ${h.target} ${h.unit}'.trim()
                            : _when(h),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 13, color: tone.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (on) ...[
                  if (counts && n > 0) ...[
                    _round(
                      Icons.remove_rounded,
                      'One less ${h.name}',
                      () => _store.setHabit(h, today, n - 1),
                    ),
                    const SizedBox(width: 6),
                  ],
                  _tick(n, done),
                ],
              ],
            ),
            if (counts) ...[
              const SizedBox(height: 10),
              SliderLine(share: n / h.target),
              const SizedBox(height: 4),
            ] else
              const SizedBox(height: 13),
            _week(),
            const SizedBox(height: 11),
            Row(
              children: [
                Text(
                  streak == 0
                      ? 'Start a new row today'
                      : '🔥 ${count(streak, 'day')} in a row',
                  style: inter(
                    size: 12.5,
                    weight: FontWeight.w700,
                    color: Pastel.ink,
                  ),
                ),
                const Spacer(),
                if (month.of > 2)
                  Text(
                    '${month.percent}% this month',
                    style: inter(size: 12.5, color: tone.muted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _round(IconData icon, String label, VoidCallback onTap) => DotButton(
    icon: icon,
    label: label,
    size: 34,
    color: const Color(0x99FFFFFF),
    iconColor: Pastel.ink,
    onTap: onTap,
  );

  /// Ticks today, or counts one more.
  Widget _tick(int n, bool done) => Semantics(
    checked: done,
    child: Pressable(
      onTap: () => _store.setHabit(
        habit,
        _store.today,
        done && habit.target == 1 ? 0 : n + 1,
      ),
      label: habit.target > 1
          ? 'One more ${habit.name}'
          : done
          ? 'Mark ${habit.name} as not done'
          : 'Mark ${habit.name} as done',
      radius: 23,
      lift: false,
      pressScale: .88,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? Pastel.ink : const Color(0xFFFFFFFF),
        ),
        child: Icon(
          done ? Icons.check_rounded : Icons.add_rounded,
          size: 24,
          color: done ? const Color(0xFFFFFFFF) : Pastel.ink,
        ),
      ),
    ),
  );

  /// Monday to Sunday; a day that has passed can still be ticked.
  Widget _week() {
    final h = habit, today = _store.today;
    final tone = Pastel.of(h.color);
    final monday = weekStart(today);
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: () {
              final d = addDays(monday, i);
              final n = h.countOn(d), done = h.doneOn(d);
              final ahead = d.isAfter(today), on = h.isOn(d);
              return Pressable(
                onTap: ahead
                    ? null
                    : () => _store.setHabit(h, d, done ? 0 : h.target),
                label:
                    '${weekdayName(d)}: '
                    '${done
                        ? 'done'
                        : ahead
                        ? 'ahead'
                        : 'not done'}',
                radius: 16,
                lift: false,
                pressScale: .88,
                child: ExcludeSemantics(
                  child: Column(
                    children: [
                      Text(
                        weekdayName(d)[0],
                        style: inter(
                          size: 11,
                          weight: sameDay(d, today)
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: sameDay(d, today) ? Pastel.ink : tone.muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ProgressRing(
                        share: done ? 0 : n / h.target,
                        color: Pastel.ink,
                        track: Colors.transparent,
                        size: 28,
                        stroke: 2.5,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: done
                                ? Pastel.ink
                                : !on && n == 0
                                ? Colors.transparent
                                : Color(ahead ? 0x40FFFFFF : 0x99FFFFFF),
                          ),
                          child: done
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: Color(0xFFFFFFFF),
                                )
                              : !on
                              ? Icon(
                                  Icons.remove_rounded,
                                  size: 14,
                                  color: tone.muted.withValues(alpha: .6),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
          ),
      ],
    );
  }
}

/// A habit's history in a sheet.
Future<void> showHabit(
  BuildContext context,
  Planner planner,
  String id,
) => openSheet(
  context,
  builder: (context) => ListenableBuilder(
    listenable: planner.store,
    builder: (context, _) {
      final store = planner.store;
      final h = store.item(id);
      // Deleted from its editor: close this too.
      if (h is! Habit) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && ModalRoute.of(context)!.isCurrent) {
            Navigator.pop(context);
          }
        });
        return const SizedBox(height: 120);
      }
      final today = store.today;
      final month = h.score(addDays(today, -29), today, today);
      final days = h.log.values.where((n) => n >= h.target).length;
      return SheetBody(
        title: '${h.emoji}  ${h.name}',
        actions: [
          DotButton(
            icon: Icons.edit_outlined,
            label: 'Change this habit',
            onTap: () => editHabit(context, planner, habit: h),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                _when(h),
                if (h.target > 1) '${h.target} ${h.unit} a day'.trim(),
                if (h.time != null) 'reminder at ${clock(h.time!)}',
              ].join('  ·  '),
              style: inter(size: 14, color: TC.muted),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Figure('${h.streak(today)}', 'Days in a row')),
                Expanded(child: Figure('${h.bestStreak(today)}', 'Best row')),
                Expanded(
                  child: Figure(
                    month.of == 0 ? '–' : '${month.percent}%',
                    'Last 30 days',
                  ),
                ),
                Expanded(child: Figure('$days', 'Days done')),
              ],
            ),
            const SizedBox(height: 20),
            Heatmap(
              today: today,
              color: h.color,
              share: (d) => h.countOn(d) / h.target,
              idle: isTouch
                  ? 'Tap a day to read it'
                  : 'Point at a day to read it',
              tip: (d) =>
                  '${shortWeekday(d)} ${shortDate(d, today)}: '
                  '${h.target > 1
                      ? '${h.countOn(d)} of ${h.target} ${h.unit}'.trim()
                      : h.doneOn(d)
                      ? 'done'
                      : h.isOn(d)
                      ? 'not done'
                      : 'day off'}',
            ),
            const SizedBox(height: 18),
            PillButton(
              label: h.archived ? 'Start again' : 'Pause this habit',
              icon: h.archived ? Icons.play_arrow_rounded : Icons.pause_rounded,
              style: PillStyle.outline,
              onTap: () {
                store.change(h.id, {'archived': h.archived ? null : true});
                Navigator.pop(context);
              },
            ),
          ],
        ),
      );
    },
  ),
);
