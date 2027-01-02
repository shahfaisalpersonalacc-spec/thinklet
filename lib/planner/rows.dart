// Tasks and events as they appear in lists.
import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'store.dart';
import 'ui.dart';

/// An emoji and a colour that suit a title: "Call mum" gets a phone.
const _hints = [
  ('call|phone|ring|baat', '📞', 'mint'),
  ('gym|workout|exercise|run|running|jog|yoga|stretch|swim', '💪', 'peach'),
  ('walk|steps', '🚶', 'mint'),
  ('buy|shop|shopping|grocer|groceries|order|milk|kharid', '🛒', 'butter'),
  ('pay|bill|rent|bank|invoice|salary|tax|money|loan', '💳', 'mint'),
  ('doctor|dentist|medicine|hospital|clinic|dawa|checkup', '🩺', 'pink'),
  ('mail|email|reply|message|letter', '✉️', 'sky'),
  ('meet|meeting|standup|interview|sync|review|client', '🤝', 'lilac'),
  ('clean|laundry|wash|dishes|tidy|safai', '🧺', 'sky'),
  ('study|homework|exam|class|lecture|course|learn|revise', '🎓', 'lilac'),
  ('read|book|kitab|chapter', '📖', 'butter'),
  ('code|bug|deploy|app|website|api|server|release', '💻', 'sky'),
  ('write|blog|essay|article|draft|report|document', '✍️', 'lime'),
  ('birthday|party|wedding|shaadi|anniversary|eid|diwali', '🎉', 'pink'),
  ('trip|travel|flight|train|visa|ticket|pack|airport', '✈️', 'sky'),
  ('cook|dinner|lunch|breakfast|khana|eat|food', '🍲', 'peach'),
  ('water|paani|pani|drink', '💧', 'sky'),
  ('plant|plants|garden', '🪴', 'mint'),
  ('car|bike|petrol|fuel|drive', '🚗', 'peach'),
  ('sleep|bed|nap|neend', '😴', 'lilac'),
  ('pray|prayer|namaz|salah|quran|meditate|temple|church', '🤲', 'mint'),
  ('design|draw|paint|photo|photos', '🎨', 'pink'),
  ('gift|present', '🎁', 'pink'),
  ('home|house|ghar|room', '🏠', 'butter'),
  ('movie|film|show|watch', '🎬', 'peach'),
];

({String emoji, String color})? lookFor(String title) {
  for (final (words, emoji, color) in _hints) {
    if (RegExp('\\b(?:$words)\\b', caseSensitive: false).hasMatch(title)) {
      return (emoji: emoji, color: color);
    }
  }
  return null;
}

/// A task's emoji and colour: from its words, else its list or goal.
({String emoji, String color}) taskLook(Task t, PlannerStore store) {
  if (lookFor(t.title) case final look?) return look;
  if (store.list(t.listId) case final l?) {
    return (emoji: l.emoji, color: l.color);
  }
  if (store.goal(t.goalId) case final g?) {
    return (emoji: g.emoji, color: g.color);
  }
  return (emoji: '📌', color: 'lilac');
}

/// The rim of an open task's box, by how important it is.
Color? priorityColor(int priority) => switch (priority) {
  3 => Pastel.of('pink').strong,
  2 => Pastel.of('butter').strong,
  1 => Pastel.of('sky').strong,
  _ => null,
};

const priorityNames = ['None', 'Low', 'Medium', 'High'];

/// The parts of a line with dots between them.
List<InlineSpan> dotted(List<InlineSpan> parts) => [
  for (final (i, p) in parts.indexed) ...[
    if (i > 0) const TextSpan(text: '  ·  '),
    p,
  ],
];

/// One task: its emoji, title and details, and the box to tick. Tap opens
/// it; on phones a swipe right ticks it and a swipe left deletes it.
class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.planner,
    required this.on,
    this.showDay = false,
  });
  final Planner planner;
  final TaskOn on;
  final bool showDay; // for lists with more than one day

  PlannerStore get _store => planner.store;
  Task get _task => on.task;

  @override
  Widget build(BuildContext context) {
    final look = taskLook(_task, _store);
    final row = Pressable(
      onTap: () => editTask(context, planner, on: on),
      label: 'Open ${_task.title}',
      whole: false,
      radius: 16,
      lift: false,
      pressScale: .985,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: on.done ? .5 : 1,
              child: EmojiTile(look.emoji, color: look.color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _task.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        inter(
                          size: 15,
                          height: 1.3,
                          weight: FontWeight.w600,
                          color: on.done ? TC.muted : TC.ink,
                        ).copyWith(
                          decoration: on.done
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: TC.muted,
                        ),
                  ),
                  if (_details() case final d when d.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(children: d),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 12.5, color: TC.muted),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            TickBox(
              done: on.done,
              color: priorityColor(_task.priority),
              label: on.done
                  ? 'Mark ${_task.title} as not done'
                  : 'Mark ${_task.title} as done',
              onTap: () => _store.toggle(on),
            ),
          ],
        ),
      ),
    );
    if (!isTouch) return row;
    return Dismissible(
      key: ValueKey('${_task.id} ${on.day}'),
      background: _swipe(
        'mint',
        on.done ? Icons.undo_rounded : Icons.check_rounded,
        Alignment.centerLeft,
      ),
      secondaryBackground: _swipe(
        'pink',
        Icons.delete_outline_rounded,
        Alignment.centerRight,
      ),
      // The list redraws itself from the store, so the row never leaves here.
      confirmDismiss: (side) async {
        if (side == DismissDirection.startToEnd) {
          _store.toggle(on);
        } else {
          await deleteTask(context, _store, on);
        }
        return false;
      },
      child: row,
    );
  }

  Widget _swipe(String color, IconData icon, Alignment side) => Container(
    alignment: side,
    margin: const EdgeInsets.symmetric(vertical: 3),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    decoration: BoxDecoration(
      color: Pastel.of(color).vivid,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Icon(icon, color: Pastel.ink),
  );

  /// "Tomorrow · 5 pm · Work · 1/3", with what's late in red.
  List<InlineSpan> _details() {
    final today = _store.today;
    final late = on.day != null && on.day!.isBefore(today) && !on.done;
    final steps = _task.subtasks;
    final parts = <InlineSpan>[
      if (_task.doing && !on.done)
        TextSpan(
          text: 'In progress',
          style: TextStyle(
            color: Pastel.of('sky').strong,
            fontWeight: FontWeight.w600,
          ),
        ),
      if ((showDay || late) && on.day != null)
        TextSpan(
          text: dayLabel(on.day!, today),
          style: late
              ? TextStyle(color: TC.danger, fontWeight: FontWeight.w600)
              : null,
        ),
      if (_task.time != null)
        TextSpan(
          text: _task.minutes == null
              ? clock(_task.time!)
              : clockSpan(_task.time!, _task.time! + _task.minutes!),
        )
      else if (_task.minutes != null)
        TextSpan(text: length(_task.minutes!)),
      if (_store.list(_task.listId) case final l?) TextSpan(text: l.name),
      if (steps.isNotEmpty)
        TextSpan(
          text: '${steps.where((s) => s.done).length}/${steps.length} steps',
        ),
      if (_task.repeats)
        TextSpan(
          children: [
            _icon(Icons.repeat_rounded),
            TextSpan(
              text:
                  ' ${repeatLabel(_task.repeat.every, days: _task.repeat.days, start: _task.date)}',
            ),
          ],
        ),
      for (final t in _task.tags) TextSpan(text: '#$t'),
      if (_task.notes.isNotEmpty) _icon(Icons.notes_rounded),
    ];
    return dotted(parts);
  }

  static InlineSpan _icon(IconData icon) => WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Icon(icon, size: 14, color: TC.muted),
  );
}

/// A coming day's event or task, as a coloured card.
class ComingCard extends StatelessWidget {
  const ComingCard({
    super.key,
    required this.planner,
    required this.item,
    required this.day,
  });
  final Planner planner;
  final PlanItem item;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final store = planner.store;
    final (:title, :more, :kind, :emoji, :color, :at, :open) = switch (item) {
      final Event e => (
        title: e.title,
        more: e.place.isEmpty ? e.notes : e.place,
        kind: 'Event',
        emoji: lookFor(e.title)?.emoji ?? '📅',
        color: e.color,
        at: switch (e.hoursOn(day)) {
          null => 'All day',
          final h => clockSpan(h.start, h.end),
        },
        open: () => editEvent(context, planner, event: e, day: day),
      ),
      final Task t => (
        title: t.title,
        more: t.notes,
        kind: 'Task',
        emoji: taskLook(t, store).emoji,
        color: taskLook(t, store).color,
        at: t.time == null ? null : clock(t.time!),
        open: () => editTask(context, planner, on: TaskOn(t, day)),
      ),
      final Goal g => (
        title: g.title,
        more: '',
        kind: 'Goal due',
        emoji: g.emoji,
        color: g.color,
        at: null,
        open: () => editGoal(context, planner, goal: g),
      ),
      _ => throw ArgumentError.value(item, 'item'),
    };
    final tone = Pastel.of(color);
    return Pressable(
      onTap: open,
      label: '$kind: $title, ${dayLabel(day, store.today)}',
      radius: 22,
      lift: false,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(22),
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                child: Row(
                  children: [
                    Emoji(emoji, size: 15),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(
                          size: 12.5,
                          weight: FontWeight.w700,
                          color: Pastel.ink,
                        ),
                      ),
                    ),
                    Text(
                      dayLabel(day, store.today),
                      style: inter(
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: tone.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                decoration: BoxDecoration(
                  color: const Color(0x8CFFFFFF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: inter(
                        size: 14,
                        height: 1.35,
                        weight: FontWeight.w700,
                        color: Pastel.ink,
                      ),
                    ),
                    if (more.isNotEmpty)
                      Text(
                        more.replaceAll('\n', ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(
                          size: 12.5,
                          height: 1.45,
                          color: tone.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (at != null)
                Container(
                  height: 32,
                  margin: const EdgeInsets.only(top: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 15,
                        color: Pastel.ink,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          at,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(
                            size: 12.5,
                            weight: FontWeight.w700,
                            color: Pastel.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A day's timed things down a dotted line: when, and a coloured card. What's
/// on now stands out, and a marker shows where the day has got to.
class DayPath extends StatelessWidget {
  const DayPath({super.key, required this.planner, required this.day});
  final Planner planner;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final store = planner.store;
    final rows = <({int? start, int? end, Widget card})>[
      for (final e in store.eventsOn(day))
        _row(
          e.hoursOn(day)?.start,
          e.hoursOn(day)?.end,
          e.title,
          e.place,
          e.color,
          lookFor(e.title)?.emoji ?? '📅',
          false,
          () => editEvent(context, planner, event: e, day: day),
        ),
      for (final t in store.tasksOn(day))
        if (t.task.time case final time?)
          _row(
            time,
            time + (t.task.minutes ?? 30),
            t.task.title,
            store.list(t.task.listId)?.name ?? '',
            taskLook(t.task, store).color,
            taskLook(t.task, store).emoji,
            t.done,
            () => editTask(context, planner, on: t),
          ),
    ]..sort((a, b) => (a.start ?? -1).compareTo(b.start ?? -1));
    final now = sameDay(day, store.today) ? store.minuteNow : null;
    // The marker sits before the first thing that hasn't begun.
    final next = now == null
        ? -1
        : rows.indexWhere((r) => r.start != null && r.start! > now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, r) in rows.indexed) ...[
          if (i == next) _nowLine(now!),
          CustomPaint(
            painter: _PathPainter(
              TC.veil2,
              Pastel.of('mint').strong,
              first: i == 0,
              last: i == rows.length - 1,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 54,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 11),
                    child: Text(
                      r.start == null ? 'All day' : clock(r.start!),
                      maxLines: 1,
                      softWrap: false,
                      style: inter(
                        size: 12,
                        weight: FontWeight.w600,
                        color: TC.muted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 22), // the line
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: r.card,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (now != null && next < 0 && rows.isNotEmpty) _nowLine(now),
      ],
    );
  }

  Widget _nowLine(int now) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(
          width: 54,
          child: Text(
            clock(now),
            maxLines: 1,
            softWrap: false,
            style: inter(size: 12, weight: FontWeight.w800, color: TC.danger),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 6, right: 6),
          child: CircleAvatar(radius: 5, backgroundColor: TC.danger),
        ),
        Expanded(
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              color: TC.danger,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ),
      ],
    ),
  );

  ({int? start, int? end, Widget card}) _row(
    int? start,
    int? end,
    String title,
    String more,
    String color,
    String emoji,
    bool done,
    VoidCallback open,
  ) {
    final now = planner.store.minuteNow;
    final on =
        !done &&
        sameDay(day, planner.store.today) &&
        start != null &&
        start <= now &&
        end! > now;
    final over = done || end != null && !on && _past(end, now);
    final tone = Pastel.of(color);
    final fg = on ? NightCard.text : Pastel.ink;
    final soft = on ? NightCard.muted : tone.muted;
    return (
      start: start,
      end: end,
      card: Opacity(
        opacity: over ? .55 : 1,
        child: Pressable(
          onTap: open,
          label: [
            title,
            if (start != null) clockSpan(start, end!),
            if (more.isNotEmpty) more,
          ].join(', '),
          radius: 18,
          lift: false,
          pressScale: .985,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(
              color: on ? NightCard.color : tone.soft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Emoji(emoji, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            inter(
                              size: 14,
                              height: 1.3,
                              weight: FontWeight.w700,
                              color: fg,
                            ).copyWith(
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: fg,
                            ),
                      ),
                      if (start != null || more.isNotEmpty)
                        Text(
                          [
                            if (on)
                              'Now, ${length(end - now)} left'
                            else if (start != null)
                              clockSpan(start, end!),
                            if (more.isNotEmpty) more,
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(size: 12, height: 1.45, color: soft),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _past(int end, int now) =>
      day.isBefore(planner.store.today) ||
      sameDay(day, planner.store.today) && end <= now;
}

/// A dot with a dotted line to the rows above and below.
class _PathPainter extends CustomPainter {
  const _PathPainter(
    this.line,
    this.dot, {
    required this.first,
    required this.last,
  });
  final Color line, dot;
  final bool first, last;

  @override
  void paint(Canvas canvas, Size size) {
    const x = 54 + 11.0, y = 19.0;
    final p = Paint()..color = line;
    for (var at = first ? y + 9 : 1.0; at < (last ? y : size.height); at += 6) {
      if ((at - y).abs() > 7) canvas.drawCircle(Offset(x, at), 1.2, p);
    }
    canvas.drawCircle(const Offset(x, y), 4, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.line != line ||
      old.dot != dot ||
      old.first != first ||
      old.last != last;
}

/// A habit for one day as a bar that fills up: striped is what's left. Tap
/// counts one more; a full bar empties again.
class HabitBar extends StatelessWidget {
  const HabitBar({
    super.key,
    required this.store,
    required this.habit,
    required this.day,
    this.height = 150,
  });
  final PlannerStore store;
  final Habit habit;
  final DateTime day;
  final double height;

  @override
  Widget build(BuildContext context) {
    final n = habit.countOn(day);
    final done = n >= habit.target;
    final tone = Pastel.of(habit.color);
    final share = (n / habit.target).clamp(0.0, 1.0);
    return Column(
      children: [
        Pressable(
          onTap: () => store.setHabit(habit, day, done ? 0 : n + 1),
          label:
              '${habit.name}, $n of ${habit.target}'
              '${done ? ', done' : ''}',
          radius: 20,
          lift: false,
          child: Container(
            height: height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: tone.soft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: CustomPaint(
              painter: HatchPainter(tone.deep.withValues(alpha: .28)),
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  TweenAnimationBuilder<double>(
                    // Never quite empty, so there's something to grow from.
                    tween: Tween(end: share == 0 ? .34 : .34 + .66 * share),
                    duration: const Duration(milliseconds: 450),
                    curve: easeRise,
                    builder: (_, v, child) => FractionallySizedBox(
                      widthFactor: 1,
                      heightFactor: v,
                      child: child,
                    ),
                    child: Container(
                      alignment: Alignment.topCenter,
                      padding: const EdgeInsets.only(top: 7),
                      decoration: BoxDecoration(
                        color: tone.vivid,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Container(
                        height: 20,
                        constraints: const BoxConstraints(minWidth: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xD9FFFFFF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: done
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Pastel.ink,
                                )
                              : Text(
                                  habit.target == 1
                                      ? '0'
                                      : '$n/${habit.target}',
                                  style: inter(
                                    size: 10.5,
                                    weight: FontWeight.w800,
                                    color: Pastel.ink,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: Pastel.ink,
                      child: Emoji(habit.emoji, size: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          habit.name,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: inter(
            size: 12,
            height: 1.25,
            weight: FontWeight.w600,
            color: TC.muted,
          ),
        ),
      ],
    );
  }
}

/// Things to start from, each on a line of its own.
class IdeaRows extends StatelessWidget {
  const IdeaRows(this.ideas, {super.key});
  final List<({String name, String emoji, String color, VoidCallback onTap})>
  ideas;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final x in ideas)
        Pressable(
          onTap: x.onTap,
          label: x.name,
          radius: 16,
          lift: false,
          pressScale: .985,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                EmojiTile(x.emoji, color: x.color, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    x.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(size: 14.5, weight: FontWeight.w600),
                  ),
                ),
                Icon(Icons.add_rounded, size: 20, color: TC.muted),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
    ],
  );
}
