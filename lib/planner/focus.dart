// Focus: a timer for one thing at a time, and the minutes that add up.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../float_views.dart';
import '../float_window.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'charts.dart';
import 'focus_timer.dart';
import 'format.dart';
import 'models.dart';
import 'page.dart';
import 'planner.dart';
import 'quick_add.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

class FocusPage extends StatelessWidget {
  const FocusPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  PlannerStore get _store => planner.store;
  FocusTimer get _timer => planner.timer;

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (context) => PageScroll(
      name: 'focus',
      store: _store,
      bottom: bottom,
      builder: (_, width) {
        final week = _week(), sessions = _sessions();
        // On a phone's side there's no height for all of it under the dial.
        final height = MediaQuery.sizeOf(context).height;
        final beside = height < 500 && width > 560;
        final clock = _clock(
          context,
          beside
              ? (height - 185).clamp(150, 230)
              : width < 820
              ? math.min(width - 96, 260)
              : (height - 610).clamp(300, 440),
          beside: beside,
        );
        if (width < 820) {
          return CardColumn([clock, _work(context), week, ?sessions]);
        }
        return CardColumns(
          [
            [Grow(child: clock), _work(context)],
            [week, ?sessions],
          ],
          shares: const [3, 2],
        );
      },
    ),
  );

  // --------------------------------------------------------------- the timer

  /// [beside]: the dial on the left and the rest beside it.
  Widget _clock(BuildContext context, double size, {required bool beside}) =>
      NightCard(
        padding: beside
            ? const EdgeInsets.all(14)
            : const EdgeInsets.fromLTRB(16, 20, 16, 24),
        child: ListenableBuilder(
          listenable: _timer,
          builder: (_, _) {
            final dial = TimerDial(timer: _timer, size: size);
            final rest = Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 40,
                  child: _timer.started || _timer.isBreak
                      ? Center(child: _state())
                      : FittedBox(fit: BoxFit.scaleDown, child: _lengths()),
                ),
                if (beside)
                  const SizedBox(height: 14)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: dial,
                  ),
                _task(context),
                const SizedBox(height: 18),
                TimerButtons(
                  timer: _timer,
                  onFloat: FloatWindow.instance.supported
                      ? () => floatTimer(context, _timer)
                      : null,
                ),
              ],
            );
            return beside
                ? Row(
                    children: [
                      dial,
                      const SizedBox(width: 16),
                      Expanded(child: rest),
                    ],
                  )
                : rest;
          },
        ),
      );

  Widget _state() => Text(
    _timer.isBreak
        ? (_timer.started ? 'Break' : 'Time for a break')
        : '${_timer.planned} minutes of focus',
    style: inter(size: 15, weight: FontWeight.w700, color: NightCard.muted),
  );

  static const _usual = [15, 25, 50];

  Widget _lengths() {
    final other = !_usual.contains(_timer.planned);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in _usual) ...[
          _length('$m min', m == _timer.planned, () => _timer.choose(m)),
          const SizedBox(width: 6),
        ],
        Builder(
          builder: (context) => _length(
            other ? length(_timer.planned) : 'Other',
            other,
            () async {
              final m = await pickFrom(context, [
                for (final m in [5, 10, 20, 30, 40, 45, 60, 90, 120])
                  (m, length(m)),
              ], current: _timer.planned);
              if (m != null) _timer.choose(m);
            },
          ),
        ),
      ],
    );
  }

  Widget _length(String text, bool on, VoidCallback onTap) => Semantics(
    selected: on,
    child: Pressable(
      onTap: onTap,
      label: text,
      radius: 19,
      lift: false,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? NightCard.text : const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(19),
        ),
        child: Text(
          text,
          style: inter(
            size: 13,
            weight: FontWeight.w700,
            color: on ? Pastel.ink : NightCard.text,
          ),
        ),
      ),
    ),
  );

  /// What the minutes are for.
  Widget _task(BuildContext context) {
    final task = _timer.task;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Pressable(
        onTap: () => _pickTask(context),
        label: task == null
            ? 'Choose a task'
            : 'Working on ${task.title}. Change',
        radius: 22,
        lift: false,
        child: Container(
          height: 44,
          padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
          decoration: BoxDecoration(
            color: const Color(0x1FFFFFFF),
            borderRadius: BorderRadius.circular(22),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Emoji(
                  task == null ? '🎯' : taskLook(task, _store).emoji,
                  size: 16,
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    task?.title ?? 'What are you working on?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(
                      size: 14,
                      weight: FontWeight.w600,
                      color: NightCard.text,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: NightCard.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickTask(BuildContext context) => openSheet<void>(
    context,
    width: 460,
    builder: (context) {
      void pick(String? id) {
        _timer.linkTask(id);
        Navigator.pop(context);
      }

      return SheetBody(
        title: 'What are you working on?',
        child: Column(
          children: [
            _choice('🎯', 'lilac', 'Nothing in particular', null, () {
              pick(null);
            }, on: _timer.task == null),
            for (final t in _store.open.take(40))
              _choice(
                taskLook(t.task, _store).emoji,
                taskLook(t.task, _store).color,
                t.task.title,
                t.day == null ? null : dayLabel(t.day!, _store.today),
                () => pick(t.task.id),
                on: _timer.task?.id == t.task.id,
              ),
          ],
        ),
      );
    },
  );

  Widget _choice(
    String emoji,
    String color,
    String title,
    String? more,
    VoidCallback onTap, {
    required bool on,
  }) => Semantics(
    selected: on,
    child: Pressable(
      onTap: onTap,
      label: more == null ? title : '$title, $more',
      radius: 16,
      lift: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            EmojiTile(emoji, color: color, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(size: 15, weight: FontWeight.w600),
              ),
            ),
            if (more != null) ...[
              const SizedBox(width: 10),
              Text(more, style: inter(size: 12.5, color: TC.muted)),
            ],
            if (on) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_rounded, size: 20, color: TC.accent),
            ],
          ],
        ),
      ),
    ),
  );

  // ------------------------------------------------------------------ cards

  /// Today's open tasks, each ready to start.
  Widget _work(BuildContext context) {
    final open = [
      ..._store.tasksOn(_store.today).where((t) => !t.done),
      ..._store.overdue,
    ];
    return TitledCard(
      title: 'Pick something for now',
      child: open.isEmpty
          ? DashedBox(
              text: 'Nothing left for today. Add a task?',
              height: 64,
              onTap: () => quickAdd(context, planner, day: _store.today),
            )
          : ListenableBuilder(
              listenable: _timer,
              builder: (_, _) => Column(
                children: [
                  for (final t in open.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _startRow(t.task),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _startRow(Task t) {
    final look = taskLook(t, _store);
    final on = _timer.task?.id == t.id && _timer.started && !_timer.isBreak;
    final going = on && _timer.running;
    return Row(
      children: [
        EmojiTile(look.emoji, color: look.color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(size: 15, weight: FontWeight.w600),
              ),
              if (on || t.minutes != null)
                Text(
                  on ? '${_timer.text} left' : length(t.minutes!),
                  style: inter(
                    size: 12.5,
                    weight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? TC.accent : TC.muted,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        DotButton(
          icon: going ? Icons.pause_rounded : Icons.play_arrow_rounded,
          label: going ? 'Pause' : 'Focus on ${t.title}',
          size: 40,
          color: on ? TC.fill : null,
          iconColor: on ? TC.onBerry : null,
          onTap: going ? _timer.pause : () => _timer.start(taskId: t.id),
        ),
      ],
    );
  }

  Widget _week() {
    final today = _store.today, monday = weekStart(today);
    final days = [
      for (var i = 0; i < 7; i++) _store.focusOn(addDays(monday, i)),
    ];
    final total = days.fold(0, (a, b) => a + b);
    return TitledCard(
      title: 'This week',
      child: FillColumn(
        children: [
          Row(
            children: [
              Expanded(child: Figure(length(_store.focusOn(today)), 'Today')),
              const SizedBox(width: 8),
              Expanded(child: Figure(length(total), 'This week')),
              const SizedBox(width: 8),
              Expanded(
                child: Figure(
                  '${_store.sessions.where((s) => !s.day.isBefore(monday)).length}',
                  'Sessions',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ColumnChart(
            values: days,
            top: minutesTop(days.fold(0, math.max)),
            unit: shortLength,
            label: (i) => weekdayNames[i].substring(0, 1),
            tip: (i) => '${weekdayNames[i]}: ${length(days[i])}',
            idle: 'Minutes of focus each day',
            color: 'lilac',
            height: 150,
            highlight: today.weekday - 1,
          ),
        ],
      ),
    );
  }

  Widget? _sessions() {
    final today = [
      ..._store.sessions
          .where((s) => sameDay(s.day, _store.today))
          .toList()
          .reversed,
    ];
    if (today.isEmpty) return null;
    return TitledCard(
      title: "Today's sessions",
      child: Column(
        children: [
          for (final s in today)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  EmojiTile(
                    lookFor(s.label)?.emoji ?? '⏳',
                    color: lookFor(s.label)?.color ?? 'lilac',
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.label.isEmpty ? 'Focus' : s.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(size: 14.5, weight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    length(s.minutes),
                    style: inter(size: 13.5, weight: FontWeight.w700),
                  ),
                  const SizedBox(width: 6),
                  DotButton(
                    icon: Icons.close_rounded,
                    label: 'Remove this session',
                    size: 30,
                    color: Colors.transparent,
                    iconColor: TC.muted,
                    onTap: () => _store.remove(s, 'Session removed'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------- the timer's pieces

/// The ring, with the mascot and the time in its middle. For dark cards.
class TimerDial extends StatelessWidget {
  const TimerDial({super.key, required this.timer, this.size = 260});
  final FocusTimer timer;
  final double size;

  @override
  Widget build(BuildContext context) => ProgressRing(
    share: timer.share,
    color: Pastel.of(timer.isBreak ? 'mint' : 'lilac').vivid,
    track: const Color(0x1FFFFFFF),
    size: size,
    stroke: size * .052,
    child: CustomPaint(
      painter: const HaloPainter(Color(0x12FFFFFF)),
      child: SizedBox.square(
        dimension: size * .84,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Mascot(
              size: size * .42,
              mood: timer.isBreak
                  ? Mood.party
                  : timer.started && !timer.running
                  ? Mood.sleepy
                  : Mood.calm,
              prop: timer.isBreak ? Prop.none : Prop.headphones,
            ),
            Semantics(
              label: '${timer.text} left',
              excludeSemantics: true,
              child: Text(
                timer.text,
                style: grotesk(
                  size: size * .19,
                  height: 1.1,
                  color: NightCard.text,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            Text(
              timer.running
                  ? (timer.isBreak ? 'Stretch a little' : 'Stay with it')
                  : timer.started
                  ? 'Paused'
                  : timer.isBreak
                  ? 'You earned it'
                  : 'Ready when you are',
              style: inter(
                size: math.max(size * .052, 11),
                color: NightCard.muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Start and pause, with ending it and floating it at the sides.
class TimerButtons extends StatelessWidget {
  const TimerButtons({super.key, required this.timer, this.onFloat});
  final FocusTimer timer;
  final VoidCallback? onFloat;

  @override
  Widget build(BuildContext context) {
    const quiet = Color(0x1FFFFFFF);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 52,
          child: timer.started || timer.isBreak
              ? DotButton(
                  icon: timer.isBreak
                      ? Icons.skip_next_rounded
                      : Icons.stop_rounded,
                  label: timer.isBreak ? 'Skip the break' : 'End it now',
                  size: 52,
                  color: quiet,
                  iconColor: NightCard.text,
                  onTap: timer.finish,
                )
              : null,
        ),
        const SizedBox(width: 20),
        DotButton(
          icon: timer.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
          label: timer.running
              ? 'Pause'
              : timer.started
              ? 'Go on'
              : 'Start',
          size: 76,
          color: Pastel.of(timer.isBreak ? 'mint' : 'lilac').vivid,
          iconColor: Pastel.ink,
          onTap: timer.running ? timer.pause : timer.start,
        ),
        const SizedBox(width: 20),
        SizedBox(
          width: 52,
          child: onFloat == null
              ? null
              : DotButton(
                  icon: Icons.picture_in_picture_alt_rounded,
                  label: 'Float on top',
                  size: 52,
                  color: quiet,
                  iconColor: NightCard.text,
                  onTap: onFloat,
                ),
        ),
      ],
    );
  }
}

/// Keeps the timer on top of other windows.
Future<void> floatTimer(BuildContext context, FocusTimer timer) async {
  final window = FloatWindow.instance;
  if (!window.ownPane) {
    return floatOnTop(
      context,
      title: 'Focus',
      builder: (_) => NightCard(
        child: ListenableBuilder(
          listenable: timer,
          builder: (_, _) => FittedBox(
            child: Column(
              children: [
                TimerDial(timer: timer, size: 240),
                const SizedBox(height: 16),
                if (timer.task case final t?)
                  SizedBox(
                    width: 260,
                    child: Text(
                      t.title,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: inter(
                        size: 15,
                        weight: FontWeight.w600,
                        color: NightCard.text,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                TimerButtons(timer: timer),
              ],
            ),
          ),
        ),
      ),
    );
  }
  FloatContent content() => FloatContent(
    kind: FloatKind.timer,
    title: timer.isBreak ? 'Break' : timer.task?.title ?? 'Focus',
    body: timer.text,
    share: timer.share,
    action: timer.running
        ? 'Pause'
        : timer.started
        ? 'Go on'
        : 'Start',
    checklist: false,
    background: cssColor(NightCard.color),
    ink: cssColor(NightCard.text),
    muted: cssColor(NightCard.muted),
  );
  void show() => floatedTimer?.show(content());
  floatedTimer = await window.openPane(
    content(),
    onEdit: (_, _) {},
    onAction: () => timer.running ? timer.pause() : timer.start(),
    onTick: timer.tick,
    onClosed: () {
      timer.removeListener(show);
      floatedTimer = null;
    },
  );
  timer.addListener(show);
}
