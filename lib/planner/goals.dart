// Goals: each a path of steps to walk down, with the tasks that belong to it.
import 'package:flutter/material.dart';

import '../phone_text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'page.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  PlannerStore get _store => planner.store;

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (context) => PageScroll(
      name: 'goals',
      store: _store,
      bottom: bottom,
      add: (label: 'New goal', onTap: () => editGoal(context, planner)),
      builder: (_, width) {
        final later = DateTime(9999);
        final open = [..._store.goals.where((g) => g.doneAt == null)]
          ..sort((a, b) => (a.due ?? later).compareTo(b.due ?? later));
        final reached = [..._store.goals.where((g) => g.doneAt != null)]
          ..sort((a, b) => b.doneAt!.compareTo(a.doneAt!));
        final beside = hasSide(width);
        if (open.isEmpty && reached.isEmpty) {
          final empty = PanelCard(
            child: EmptyState(
              title: 'What do you want to reach?',
              text:
                  'Write it down, break it into steps, and take them one by '
                  'one.',
              mood: Mood.happy,
              prop: Prop.flag,
              color: 'pink',
              size: 150,
              action: PillButton(
                label: 'New goal',
                icon: Icons.add_rounded,
                onTap: () => editGoal(context, planner),
              ),
            ),
          );
          return beside
              ? CardColumns(
                  [
                    [empty],
                    [_ideas(context)],
                  ],
                  fixed: const [null, 340],
                )
              : empty;
        }
        final own = beside ? width - 340 - gap : width;
        // The place for a new one is as big as what's left of the page.
        final main = [
          if (open.isNotEmpty)
            CardGrid(
              width: own,
              min: 340,
              max: open.length.clamp(1, 4),
              children: [
                for (final g in open)
                  GoalCard(key: ValueKey(g.id), planner: planner, goal: g),
              ],
            ),
          Grow(
            child: DashedBox(
              text: 'New goal',
              height: 92,
              radius: 24,
              onTap: () => editGoal(context, planner),
            ),
          ),
        ];
        if (!beside) {
          return CardColumn([
            ...main,
            if (reached.isNotEmpty) _reached(context, reached),
          ]);
        }
        return CardColumns(
          [
            main,
            [
              _sum(open, reached),
              if (reached.isNotEmpty) _reached(context, reached),
              _ideas(context),
            ],
          ],
          fixed: const [null, 340],
        );
      },
    ),
  );

  /// All goals in two lines.
  Widget _sum(List<Goal> open, List<Goal> reached) {
    var all = (done: 0, of: 0);
    for (final g in open) {
      final s = _store.goalScore(g);
      all = (done: all.done + s.done, of: all.of + s.of);
    }
    return NightCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  open.isEmpty
                      ? 'All reached!'
                      : '${count(open.length, 'goal')} on the way',
                  style: grotesk(size: 20, height: 1.3, color: NightCard.text),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (all.of > 0) '${all.done} of ${all.of} steps taken.',
                    if (reached.isNotEmpty) '${reached.length} reached.',
                    if (all.of == 0 && reached.isEmpty)
                      'Break one into steps to get going.',
                  ].join(' '),
                  style: inter(
                    size: 13.5,
                    height: 1.45,
                    color: NightCard.muted,
                  ),
                ),
              ],
            ),
          ),
          const Mascot(size: 96, mood: Mood.happy, prop: Prop.flag),
        ],
      ),
    );
  }

  Widget _ideas(BuildContext context) {
    final have = {for (final g in _store.goals) g.title.trim().toLowerCase()};
    return TitledCard(
      title: 'Ideas',
      child: IdeaRows([
        for (final (title, emoji, color) in const [
          ('Read 12 books this year', '📚', 'butter'),
          ('Save for something big', '💰', 'mint'),
          ('Get fit', '💪', 'peach'),
          ('Learn a new skill', '🧠', 'lilac'),
          ('Finish a project', '🚀', 'sky'),
          ('Plan a trip', '✈️', 'pink'),
        ])
          if (!have.contains(title.toLowerCase()))
            (
              name: title,
              emoji: emoji,
              color: color,
              onTap: () => editGoal(
                context,
                planner,
                start: {'title': title, 'emoji': emoji, 'color': color},
              ),
            ),
      ]),
    );
  }

  Widget _reached(BuildContext context, List<Goal> goals) => TitledCard(
    title: 'Reached',
    child: Column(
      children: [
        for (final g in goals)
          Pressable(
            onTap: () => editGoal(context, planner, goal: g),
            label:
                'Open ${g.title}, reached on '
                '${shortDate(g.doneAt!, _store.today)}',
            radius: 16,
            lift: false,
            pressScale: .985,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  EmojiTile(g.emoji, color: g.color, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(size: 15, weight: FontWeight.w600),
                        ),
                        Text(
                          shortDate(g.doneAt!, _store.today),
                          style: inter(size: 12.5, color: TC.muted),
                        ),
                      ],
                    ),
                  ),
                  const Emoji('🏆', size: 22),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// A goal with its ring, its path of steps and its tasks.
class GoalCard extends StatelessWidget {
  const GoalCard({super.key, required this.planner, required this.goal});
  final Planner planner;
  final Goal goal;

  PlannerStore get _store => planner.store;

  void _tick(int i) => _store.change(goal.id, {
    'steps': [
      for (final (j, s) in goal.steps.indexed)
        PlanStep(s.text, done: j == i ? !s.done : s.done).toJson(),
    ],
  });

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of(goal.color);
    final s = _store.goalScore(goal);
    final tasks = _store.tasksOfGoal(goal);
    final tasksDone = tasks.where((t) => t.doneOn(_store.today)).length;
    final ready = s.of > 0 && s.done == s.of;
    final days = goal.due == null ? null : daysBetween(_store.today, goal.due!);
    return Pressable(
      onTap: () => editGoal(context, planner, goal: goal),
      label: 'Open ${goal.title}',
      whole: false,
      radius: 24,
      lift: false,
      pressScale: .99,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 12),
              child: Row(
                children: [
                  ProgressRing(
                    share: s.share,
                    color: tone.deep,
                    track: tone.deep.withValues(alpha: .16),
                    size: 58,
                    stroke: 5,
                    child: Emoji(goal.emoji, size: 24),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: grotesk(
                            size: 17,
                            height: 1.25,
                            color: Pastel.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (s.of > 0) '${s.percent}%',
                            if (days != null)
                              days < 0
                                  ? '${count(-days, 'day')} late'
                                  : days == 0
                                  ? 'due today'
                                  : '${count(days, 'day')} left',
                            if (s.of == 0 && days == null) 'No steps yet',
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(
                            size: 13,
                            weight: FontWeight.w600,
                            color: days != null && days < 0
                                ? const Color(0xFFA3123A)
                                : tone.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: const Color(0x8CFFFFFF),
                borderRadius: BorderRadius.circular(19),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (goal.notes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        goal.notes,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 13, height: 1.45, color: tone.muted),
                      ),
                    ),
                  _path(tone),
                  _AddStep(store: _store, goal: goal),
                ],
              ),
            ),
            if (tasks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 3),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 16,
                      color: Pastel.ink,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '$tasksDone of ${count(tasks.length, 'task')} done',
                        style: inter(
                          size: 13,
                          weight: FontWeight.w600,
                          color: Pastel.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (ready)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Pressable(
                  onTap: () => _reach(context),
                  label: 'Mark ${goal.title} as reached',
                  radius: 21,
                  lift: false,
                  child: Container(
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Pastel.ink,
                      borderRadius: BorderRadius.circular(21),
                    ),
                    child: Text(
                      'I did it! 🎉',
                      style: inter(
                        size: 14.5,
                        weight: FontWeight.w700,
                        color: NightCard.text,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _reach(BuildContext context) {
    _store.change(goal.id, {
      'done_at': _store.clock().toUtc().toIso8601String(),
    });
    openSheet<void>(
      context,
      width: 400,
      builder: (context) => SheetBody(
        title: 'Goal reached',
        child: EmptyState(
          title: goal.title,
          text: 'You set out to do this, and you did. Well done!',
          mood: Mood.party,
          prop: Prop.flag,
          color: goal.color,
          size: 170,
        ),
      ),
    );
  }

  /// The steps down a dotted line. Long ones start at the first open step.
  Widget _path(Pastel tone) {
    final steps = goal.steps;
    final next = steps.indexWhere((s) => !s.done);
    const most = 5;
    var from = 0;
    if (steps.length > most) {
      from = (next < 0 ? steps.length : next - 1).clamp(0, steps.length - most);
    }
    final shown = steps.skip(from).take(most).toList();
    final hidden = steps.length - from - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (from > 0)
          Padding(
            padding: const EdgeInsets.only(left: 30, bottom: 3),
            child: Text(
              '$from done before',
              style: inter(size: 12, color: tone.muted),
            ),
          ),
        for (final (i, s) in shown.indexed)
          Pressable(
            onTap: () => _tick(from + i),
            label: s.done
                ? 'Mark ${s.text} as not done'
                : 'Mark ${s.text} as done',
            radius: 12,
            lift: false,
            pressScale: .985,
            child: CustomPaint(
              painter: _StepPainter(
                tone.deep,
                done: s.done,
                next: from + i == next,
                up: i > 0,
                down: i < shown.length - 1,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(30, 7, 0, 7),
                child: Text(
                  s.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      inter(
                        size: 14,
                        height: 1.35,
                        weight: from + i == next
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: s.done ? tone.muted : Pastel.ink,
                      ).copyWith(
                        decoration: s.done ? TextDecoration.lineThrough : null,
                        decorationColor: tone.muted,
                      ),
                ),
              ),
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(left: 30, top: 2),
            child: Text(
              '$hidden more',
              style: inter(size: 12, color: tone.muted),
            ),
          ),
      ],
    );
  }
}

/// A step's circle, joined to its neighbours by dots.
class _StepPainter extends CustomPainter {
  const _StepPainter(
    this.color, {
    required this.done,
    required this.next,
    required this.up,
    required this.down,
  });
  final Color color;
  final bool done, next, up, down;

  @override
  void paint(Canvas canvas, Size size) {
    const x = 9.0, y = 16.5, r = 8.0;
    final dots = Paint()..color = color.withValues(alpha: .5);
    for (var at = up ? 1.0 : y; at < (down ? size.height : y); at += 5) {
      if ((at - y).abs() > r + 2) canvas.drawCircle(Offset(x, at), 1.1, dots);
    }
    const middle = Offset(x, y);
    if (done) {
      canvas.drawCircle(middle, r, Paint()..color = color);
      canvas.drawPath(
        Path()
          ..moveTo(x - 3.6, y + .2)
          ..lineTo(x - 1, y + 2.8)
          ..lineTo(x + 3.8, y - 2.6),
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      return;
    }
    canvas.drawCircle(
      middle,
      r - 1,
      Paint()
        ..color = color.withValues(alpha: next ? 1 : .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    if (next) canvas.drawCircle(middle, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StepPainter old) =>
      old.color != color ||
      old.done != done ||
      old.next != next ||
      old.up != up ||
      old.down != down;
}

/// A line to write the next step on.
class _AddStep extends StatefulWidget {
  const _AddStep({required this.store, required this.goal});
  final PlannerStore store;
  final Goal goal;

  @override
  State<_AddStep> createState() => _AddStepState();
}

class _AddStepState extends State<_AddStep> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final text = _text.text.trim();
    final steps = widget.goal.steps;
    if (text.isEmpty || steps.length >= 50) return;
    widget.store.change(widget.goal.id, {
      'steps': [for (final s in steps) s.toJson(), PlanStep(text).toJson()],
    });
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tone = Pastel.of(widget.goal.color);
    return Row(
      children: [
        Icon(Icons.add_rounded, size: 19, color: tone.muted),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            contextMenuBuilder: textMenu,
            controller: _text,
            focusNode: _focus,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            cursorColor: Pastel.ink,
            onSubmitted: (_) => _add(),
            style: inter(size: 14, color: Pastel.ink),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              border: InputBorder.none,
              hintText: 'Add a step',
              hintStyle: inter(size: 14, color: tone.muted),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
          ),
        ),
      ],
    );
  }
}
