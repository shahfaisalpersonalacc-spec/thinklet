// The day at a glance. It opens on today; the week strip (on wide screens the
// month) shows any other day.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shell.dart';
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
import 'think.dart';
import 'ui.dart';

class TodayPage extends StatefulWidget {
  const TodayPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  DateTime? _picked; // null: today, also after midnight
  bool _all = false; // every task, not only the first ones

  Planner get _planner => widget.planner;
  PlannerStore get _store => _planner.store;
  DateTime get _day => _picked ?? _store.today;
  bool get _isToday => sameDay(_day, _store.today);

  void _pick(DateTime d) => setState(() {
    _picked = sameDay(d, _store.today) ? null : d;
    _all = false;
  });

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (_) => PageScroll(
      name: 'today',
      store: _store,
      bottom: widget.bottom,
      add: (
        label: 'Add a task or an event',
        onTap: () => quickAdd(context, _planner, day: _day),
      ),
      builder: (_, width) {
        final strip = WeekStrip(
          day: _day,
          today: _store.today,
          score: _store.scoreOn,
          marks: _store.marksOn,
          onPick: _pick,
        );
        final claude = _claudeCard();
        final coming = _comingUp();
        if (width < 640) {
          return CardColumn([
            strip,
            if (_store.isEmpty)
              _welcome()
            else ...[
              _progress(tall: false),
              _tiles(),
            ],
            _tasks(),
            ?claude,
            _habits(),
            _schedule(),
            _focus(),
            if (coming.isNotEmpty) _coming(coming, sideways: true),
          ]);
        }
        final left = [
          if (_store.isEmpty) _welcome() else _tiles(),
          Grow(child: _tasks()),
          ?claude,
        ];
        if (width < 1040) {
          return CardColumn([
            strip,
            CardColumns([
              [...left, if (coming.isNotEmpty) _coming(coming)],
              [
                _progress(tall: true),
                _habits(),
                Grow(child: _schedule()),
                _focus(),
              ],
            ]),
          ]);
        }
        return CardColumns(
          [
            left,
            [_progress(tall: true), Grow(child: _habits()), _focus()],
            [
              PanelCard(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: MonthPicker(
                  day: _day,
                  today: _store.today,
                  score: _store.scoreOn,
                  marks: _store.marksOn,
                  onPick: _pick,
                ),
              ),
              Grow(child: _schedule()),
              if (coming.isNotEmpty) _coming(coming),
            ],
          ],
          shares: const [11, 9, 1],
          fixed: const [null, null, 320],
        );
      },
    ),
  );

  // ------------------------------------------------------------------- cards

  /// For a planner with nothing in it yet.
  Widget _welcome() {
    final tone = Pastel.of('lilac');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(24),
      ),
      child: CustomPaint(
        painter: DecoPainter(Deco.burst, tone.vivid.withValues(alpha: .3)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Welcome to your planner 👋',
                          style: grotesk(
                            size: 21,
                            height: 1.25,
                            color: Pastel.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Add your first task, or start a small habit. '
                          'Everything shows up here, day by day.',
                          style: inter(
                            size: 14,
                            height: 1.45,
                            color: tone.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Mascot(size: 92, color: 'mint'),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, icon, onTap) in [
                    (
                      'Add a task',
                      Icons.add_rounded,
                      () => quickAdd(context, _planner, day: _day),
                    ),
                    (
                      'Start a habit',
                      Icons.eco_rounded,
                      () => editHabit(context, _planner),
                    ),
                    if (_planner.ai != null)
                      (
                        'Plan with Thinklet',
                        Icons.auto_awesome_rounded,
                        () => planThoughts(context, _planner),
                      ),
                  ])
                    _onColour(label, icon, onTap),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A dark pill on a coloured card.
  Widget _onColour(String label, IconData icon, VoidCallback onTap) =>
      Pressable(
        onTap: onTap,
        label: label,
        radius: 20,
        lift: false,
        child: Container(
          height: 40,
          padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
          decoration: BoxDecoration(
            color: Pastel.ink,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: NightCard.text),
              const SizedBox(width: 7),
              Text(
                label,
                style: inter(
                  size: 13.5,
                  weight: FontWeight.w700,
                  color: NightCard.text,
                ),
              ),
            ],
          ),
        ),
      );

  /// How far the day has come, with the mascot's view of it.
  Widget _progress({required bool tall}) {
    final s = _store.scoreOn(_day);
    final left = s.of - s.done;
    final all = s.of > 0 && left == 0;
    final mood = all
        ? Mood.party
        : s.share >= .5
        ? Mood.happy
        : Mood.calm;
    final tone = Pastel.of('pink');
    final title = _isToday
        ? 'Happy ${weekdayName(_day)}${tall ? '' : ' 👋'}'
        : dayLabel(_day, _store.today);
    final line = s.of == 0
        ? 'Nothing planned yet'
        : all
        ? 'Everything done!'
        : '${s.done} of ${s.of} done';
    final streak = _store.streak;
    final note = !_isToday
        ? _small('Back to today', Icons.undo_rounded, () => _pick(_store.today))
        : streak > 1
        ? _small('🔥 $streak days', null, null)
        : null;
    Widget mascot(double size) => CustomPaint(
      painter: HaloPainter(const Color(0x66FFFFFF)),
      child: Padding(
        padding: EdgeInsets.all(size * .06),
        child: Mascot(size: size, mood: mood),
      ),
    );
    final heading = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        maxLines: 1,
        style: grotesk(size: 18, height: 1.3, color: Pastel.ink),
      ),
    );
    Widget percent(double size) => Text(
      '${s.percent}%',
      maxLines: 1,
      style: grotesk(size: size, height: 1.15, color: Pastel.ink),
    );
    final under = Text(
      line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: inter(size: 13.5, weight: FontWeight.w500, color: tone.muted),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: tall
          ? const EdgeInsets.fromLTRB(18, 16, 18, 18)
          : const EdgeInsets.fromLTRB(16, 13, 8, 13),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(24),
      ),
      child: tall
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: heading),
                    ?note,
                  ],
                ),
                const SizedBox(height: 8),
                Center(child: mascot(168)),
                const SizedBox(height: 8),
                Center(child: percent(42)),
                Center(child: under),
                const SizedBox(height: 10),
                SliderLine(share: s.share),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final (i, (label, icon, onTap)) in [
                      (
                        'Add something',
                        Icons.add_rounded,
                        () => quickAdd(context, _planner, day: _day),
                      ),
                      if (_planner.ai != null)
                        (
                          'Plan this day',
                          Icons.auto_awesome_rounded,
                          () => planDay(context, _planner, _day),
                        ),
                      (
                        'Focus',
                        Icons.play_arrow_rounded,
                        () => _planner.go(AppTab.focus),
                      ),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      DotButton(
                        icon: icon,
                        label: label,
                        size: 48,
                        color: const Color(0xFFFFFFFF),
                        iconColor: Pastel.ink,
                        onTap: onTap,
                      ),
                    ],
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      const SizedBox(height: 6),
                      percent(32),
                      under,
                      const SizedBox(height: 5),
                      SliderLine(share: s.share),
                      if (note != null) ...[const SizedBox(height: 7), note],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                mascot(112),
              ],
            ),
    );
  }

  /// A small white pill on the progress card.
  Widget _small(String text, IconData? icon, VoidCallback? onTap) => Pressable(
    onTap: onTap,
    label: text,
    radius: 14,
    lift: false,
    child: Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xB3FFFFFF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: Pastel.ink),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: inter(size: 12, weight: FontWeight.w700, color: Pastel.ink),
          ),
        ],
      ),
    ),
  );

  Widget _tiles() {
    final tasks = _store.tasksOn(_day), habits = _store.habitsOn(_day);
    final tasksDone = tasks.where((t) => t.done).length;
    final habitsDone = habits.where((h) => h.doneOn(_day)).length;
    return Row(
      children: [
        for (final (i, tile) in [
          StatTile(
            value: tasks.isEmpty ? '0' : '$tasksDone/${tasks.length}',
            label: 'Tasks',
            emoji: '✅',
            color: 'mint',
            deco: Deco.blocks,
            share: tasks.isEmpty ? 0 : tasksDone / tasks.length,
            onTap: () => _planner.go(AppTab.tasks),
          ),
          StatTile(
            value: habits.isEmpty ? '0' : '$habitsDone/${habits.length}',
            label: 'Habits',
            emoji: '🌱',
            color: 'butter',
            deco: Deco.petals,
            share: habits.isEmpty ? 0 : habitsDone / habits.length,
            onTap: () => _planner.go(AppTab.habits),
          ),
          StatTile(
            value: length(_store.focusOn(_day)),
            label: 'Focus',
            emoji: '⏳',
            color: 'lilac',
            deco: Deco.rings,
            onTap: () => _planner.go(AppTab.focus),
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: tile),
        ],
      ],
    );
  }

  Widget _tasks() {
    final tasks = _store.tasksOn(_day);
    final late = _isToday ? _store.overdue : const <TaskOn>[];
    final shown = [
      ...tasks.where((t) => !t.done),
      ...tasks.where((t) => t.done),
    ];
    const most = 9;
    final more = shown.length - most;
    return TitledCard(
      title: _isToday
          ? "Today's tasks"
          : 'Tasks, ${midDayLabel(_day, _store.today)}',
      action: TextLink('See all', onTap: () => _planner.go(AppTab.tasks)),
      child: FillColumn(
        children: [
          QuickAddField(planner: _planner, day: _day),
          const SizedBox(height: 6),
          if (late.isNotEmpty) ...[
            Row(
              children: [
                const SizedBox(width: 2),
                Expanded(
                  child: Text(
                    'Late  ·  ${late.length}',
                    style: inter(
                      size: 13,
                      weight: FontWeight.w700,
                      color: TC.danger,
                    ),
                  ),
                ),
                TextLink(
                  'Move to today',
                  onTap: () => _store.moveToToday(late),
                ),
              ],
            ),
            for (final t in late.take(5))
              TaskRow(planner: _planner, on: t, showDay: true),
            if (late.length > 5)
              Align(
                alignment: Alignment.centerLeft,
                child: TextLink(
                  '${late.length - 5} more',
                  onTap: () => _planner.go(AppTab.tasks),
                ),
              ),
            if (shown.isNotEmpty)
              Divider(height: 14, thickness: 1, color: TC.line),
          ],
          for (final t in _all || more < 2 ? shown : shown.take(most))
            TaskRow(planner: _planner, on: t),
          if (more > 1 && !_all)
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                'Show $more more',
                onTap: () => setState(() => _all = true),
              ),
            ),
          if (shown.isEmpty && late.isEmpty)
            EmptyState(
              title: _isToday ? 'A free day so far' : 'Nothing here yet',
              text: 'Type a task above. "Pay rent on Friday" works too.',
              size: 96,
              mood: Mood.calm,
              prop: Prop.pencil,
              color: 'mint',
            )
          else
            const Grow(child: SizedBox()), // the rows stay together
        ],
      ),
    );
  }

  Widget _habits() {
    final habits = _store.habitsOn(_day);
    return TitledCard(
      title: 'Habits',
      bleed: true,
      action: TextLink('See all', onTap: () => _planner.go(AppTab.habits)),
      child: habits.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: DashedBox(
                text: _store.habits.isEmpty
                    ? 'Start a small habit'
                    : 'No habits on this day',
                height: 84,
                onTap: () => editHabit(context, _planner),
              ),
            )
          : LayoutBuilder(
              builder: (_, c) {
                const space = 8.0;
                final room = (c.maxWidth - 36 + space) / habits.length - space;
                return SideScroll(
                  space: space,
                  children: [
                    for (final h in habits)
                      SizedBox(
                        width: room < 50 ? 62 : math.min(room, 140),
                        child: HabitBar(
                          store: _store,
                          habit: h,
                          day: _day,
                          height: math.max(150, c.minHeight - 46),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }

  Widget _schedule() {
    final some =
        _store.eventsOn(_day).isNotEmpty ||
        _store.tasksOn(_day).any((t) => t.task.time != null);
    return TitledCard(
      title: 'Schedule',
      padding: const EdgeInsets.fromLTRB(18, 14, 16, 16),
      action: DotButton(
        icon: Icons.add_rounded,
        label: 'New event',
        size: 34,
        onTap: () => editEvent(context, _planner, day: _day),
      ),
      child: some
          ? DayPath(planner: _planner, day: _day)
          : DashedBox(
              text: 'Nothing at a set time',
              height: 64,
              onTap: () => editEvent(context, _planner, day: _day),
            ),
    );
  }

  /// The running timer, or the task to take on next.
  Widget _focus() => ListenableBuilder(
    listenable: _planner.timer,
    builder: (_, _) {
      final timer = _planner.timer;
      final tone = Pastel.of('lilac');
      if (timer.started) {
        return NightCard(
          padding: const EdgeInsets.all(16),
          onTap: () => _planner.go(AppTab.focus),
          child: Row(
            children: [
              ProgressRing(
                share: timer.share,
                color: tone.vivid,
                track: const Color(0x26FFFFFF),
                size: 54,
                stroke: 5,
                child: Emoji(timer.isBreak ? '☕' : '⏳'),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      timer.text,
                      style: grotesk(
                        size: 24,
                        height: 1.2,
                        color: NightCard.text,
                      ),
                    ),
                    Text(
                      timer.isBreak
                          ? 'Break'
                          : timer.task?.title ?? 'Time to focus',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(size: 13, color: NightCard.muted),
                    ),
                  ],
                ),
              ),
              DotButton(
                icon: timer.running
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                label: timer.running ? 'Pause' : 'Go on',
                size: 44,
                color: tone.vivid,
                iconColor: Pastel.ink,
                onTap: timer.running ? timer.pause : timer.start,
              ),
            ],
          ),
        );
      }
      final next = _next;
      return NightCard(
        padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    next == null ? 'Time to focus?' : 'Up next',
                    style: inter(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: NightCard.muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    next?.task.title ?? 'Put the phone away for a while',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: grotesk(
                      size: 16,
                      height: 1.3,
                      color: NightCard.text,
                    ),
                  ),
                  const SizedBox(height: 11),
                  Pressable(
                    onTap: () {
                      if (timer.isBreak) timer.finish(); // focus, not a break
                      timer.start(taskId: next?.task.id);
                    },
                    label: 'Focus for ${timer.planned} minutes',
                    radius: 18,
                    lift: false,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.fromLTRB(10, 0, 15, 0),
                      decoration: BoxDecoration(
                        color: tone.vivid,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: Pastel.ink,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${timer.planned} min',
                            style: inter(
                              size: 13.5,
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
            const Mascot(size: 104, mood: Mood.calm, prop: Prop.headphones),
          ],
        ),
      );
    },
  );

  /// What to do now: what's in progress, then the most important.
  TaskOn? get _next {
    final open = [
      ..._store.tasksOn(_store.today).where((t) => !t.done),
      ..._store.overdue,
    ];
    if (open.isEmpty) return null;
    int rank(TaskOn t) => (t.task.doing ? 10 : 0) + t.task.priority;
    return open.reduce((a, b) => rank(b) > rank(a) ? b : a);
  }

  /// A paper note, a little askew: let Claude find times for the day.
  Widget? _claudeCard() {
    if (_planner.ai == null || _day.isBefore(_store.today)) return null;
    final free = _store
        .tasksOn(_day)
        .where((t) => !t.done && t.task.time == null);
    final n = free.length + (_isToday ? _store.overdue.length : 0);
    if (n < 2) return null;
    final tone = Pastel.of('lime');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: CustomPaint(
        painter: DashPainter(TC.veil2, radius: 24),
        child: Transform.rotate(
          angle: -.016,
          child: Pressable(
            onTap: () => planDay(context, _planner, _day),
            label: 'Plan this day with Thinklet',
            radius: 24,
            lift: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              decoration: BoxDecoration(
                color: tone.soft,
                borderRadius: BorderRadius.circular(24),
              ),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    const Emoji('✨', size: 26),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isToday ? 'Plan my day' : 'Plan this day',
                            style: grotesk(
                              size: 17,
                              height: 1.3,
                              color: Pastel.ink,
                            ),
                          ),
                          Text(
                            '${count(n, 'task')} without a time. Thinklet finds '
                            'a good moment for each.',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: inter(
                              size: 13,
                              height: 1.4,
                              color: tone.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    const CircleAvatar(
                      radius: 19,
                      backgroundColor: Pastel.ink,
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 20,
                        color: NightCard.text,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The first few things of the next two weeks. What comes every day or so
  /// is left out.
  List<(DateTime, PlanItem)> _comingUp() {
    final out = <(DateTime, PlanItem)>[];
    for (var i = 1; i <= 14 && out.length < 4; i++) {
      final d = addDays(_store.today, i);
      out.addAll([
        for (final e in _store.eventsOn(d))
          if (!e.repeat.often && sameDay(e.beganFor(d)!, d)) (d, e),
        for (final t in _store.tasksOn(d))
          if (!t.task.repeat.often && !t.done) (d, t.task),
        for (final g in _store.goals)
          if (g.doneAt == null && g.due != null && sameDay(g.due!, d)) (d, g),
      ]);
    }
    return [...out.take(4)];
  }

  Widget _coming(List<(DateTime, PlanItem)> items, {bool sideways = false}) {
    final cards = [
      for (final (d, x) in items)
        ComingCard(planner: _planner, item: x, day: d),
    ];
    return TitledCard(
      title: 'Coming up',
      bleed: true,
      action: TextLink('Calendar', onTap: () => _planner.go(AppTab.calendar)),
      child: sideways && cards.length > 1
          ? SideScroll(
              children: [for (final c in cards) SizedBox(width: 228, child: c)],
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, c) in cards.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    c,
                  ],
                ],
              ),
            ),
    );
  }
}
