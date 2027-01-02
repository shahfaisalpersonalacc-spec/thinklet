import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'edit_parts.dart';
import 'edit_task.dart';
import 'models.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

/// Opens a goal to change, or a new one that starts with [start].
Future<void> editGoal(
  BuildContext context,
  Planner planner, {
  Goal? goal,
  Json start = const {},
}) => openEditor<Goal>(
  context,
  planner.store,
  kind: 'goal',
  item: goal,
  start: goal == null ? {'emoji': '🎯', 'color': 'lilac', ...start} : const {},
  builder: (draft) => _GoalEditor(planner, draft, goal),
);

class _GoalEditor extends StatefulWidget {
  const _GoalEditor(this.planner, this.draft, this.goal);
  final Planner planner;
  final Draft draft;
  final Goal? goal;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends EditorState<_GoalEditor> {
  @override
  Draft get draft => widget.draft;
  @override
  Planner get planner => widget.planner;

  bool get _isNew => widget.goal == null;

  static const _emojis = [
    '🎯', '🚀', '🎓', '💼', '💰', '🏃', '✈️', '🏠', '❤️', '📚', '🎨', '🏆', //
  ];

  @override
  Widget build(BuildContext context) {
    final done = now['done_at'] != null;
    return SheetBody(
      title: _isNew ? 'New goal' : 'Goal',
      actions: [
        if (!_isNew)
          DotButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete goal',
            iconColor: TC.danger,
            onTap: () {
              draft.dropped = true;
              store.remove(widget.goal!, 'Goal deleted');
              Navigator.pop(context);
            },
          ),
      ],
      buttons: [
        if (!_isNew)
          Expanded(
            child: PillButton(
              label: done ? 'Open again' : 'Reached it',
              icon: done ? Icons.undo_rounded : Icons.emoji_events_outlined,
              style: PillStyle.outline,
              onTap: () {
                draft.set(
                  'done_at',
                  done ? null : store.clock().toUtc().toIso8601String(),
                );
                Navigator.pop(context);
                if (!done) store.say?.call('Goal reached. Well done! 🎉');
              },
            ),
          ),
        Expanded(
          child: PillButton(
            label: _isNew ? 'Add goal' : 'Save',
            icon: _isNew ? Icons.add_rounded : null,
            enabled: now['title'] != null,
            onTap: () => Navigator.pop(context, true),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          nameBox(
            'title',
            'What do you want to reach?',
            autofocus: _isNew,
            lines: 3,
            maxLength: 200,
          ),
          StepsEditor(
            planner: planner,
            goal: true,
            steps: PlanStep.list(now['steps']),
            title: () => box('title').text,
            onChanged: (steps) =>
                draft.set('steps', [for (final s in steps) s.toJson()]),
          ),
          if (!_isNew) ..._tasks(widget.goal!),
          const FieldLabel('Details'),
          dayRow('due', 'Due', icon: Icons.flag_outlined),
          const FieldLabel('Icon'),
          EmojiRow(
            value: now['emoji'] as String? ?? '🎯',
            options: _emojis,
            onPick: (e) => set('emoji', e),
          ),
          const FieldLabel('Colour'),
          ColorRow(
            value: now['color'] as String? ?? 'lilac',
            onPick: (c) => set('color', c),
          ),
          const SizedBox(height: 14),
          SheetField(
            controller: box('notes'),
            hint: 'Why it matters, notes…',
            lines: 8,
            maxLength: 5000,
          ),
        ],
      ),
    );
  }

  /// The tasks that belong to it, kept up to date while it's open.
  List<Widget> _tasks(Goal goal) => [
    FieldLabel(
      'Tasks for this goal',
      action: TextLink(
        'Add a task',
        onTap: () => editTask(context, planner, start: {'goal_id': goal.id}),
      ),
    ),
    ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final tasks = store.tasksOfGoal(goal);
        if (tasks.isEmpty) {
          return Text('None yet.', style: inter(size: 13.5, color: TC.muted));
        }
        // One that repeats, on the day it's next for.
        final open = {for (final t in store.open) t.task.id: t};
        return Column(
          children: [
            for (final t in tasks)
              TaskRow(
                planner: planner,
                on: open[t.id] ?? TaskOn(t, t.date),
                showDay: true,
              ),
          ],
        );
      },
    ),
  ];
}
