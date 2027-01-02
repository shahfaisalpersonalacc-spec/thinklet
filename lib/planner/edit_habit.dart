import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'edit_parts.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'ui.dart';

/// Habits to start with.
const habitIdeas = <Json>[
  {
    'name': 'Drink water',
    'emoji': '💧',
    'color': 'sky',
    'target': 8,
    'unit': 'glasses',
  },
  {
    'name': 'Exercise',
    'emoji': '💪',
    'color': 'peach',
    'days': [1, 3, 5],
  },
  {'name': 'Read', 'emoji': '📖', 'color': 'butter'},
  {'name': 'Walk', 'emoji': '🚶', 'color': 'mint', 'target': 30, 'unit': 'min'},
  {'name': 'Meditate', 'emoji': '🧘', 'color': 'lilac'},
  {'name': 'Sleep by 11', 'emoji': '😴', 'color': 'lilac', 'time': '22:30'},
  {'name': 'Write a page', 'emoji': '✍️', 'color': 'lime'},
  {
    'name': 'Pray',
    'emoji': '🤲',
    'color': 'mint',
    'target': 5,
    'unit': 'times',
  },
  {'name': 'No sugar', 'emoji': '🍎', 'color': 'pink'},
  {
    'name': 'Practise English',
    'emoji': '🗣️',
    'color': 'sky',
    'days': [1, 2, 3, 4, 5],
  },
];

/// Opens a habit to change, or a new one that starts with [start].
Future<void> editHabit(
  BuildContext context,
  Planner planner, {
  Habit? habit,
  Json start = const {},
}) => openEditor<Habit>(
  context,
  planner.store,
  kind: 'habit',
  item: habit,
  needs: 'name',
  start: habit == null ? {'emoji': '✨', 'color': 'mint', ...start} : const {},
  builder: (draft) => _HabitEditor(planner, draft, habit),
);

class _HabitEditor extends StatefulWidget {
  const _HabitEditor(this.planner, this.draft, this.habit);
  final Planner planner;
  final Draft draft;
  final Habit? habit;

  @override
  State<_HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends EditorState<_HabitEditor> {
  @override
  Draft get draft => widget.draft;
  @override
  Planner get planner => widget.planner;

  bool get _isNew => widget.habit == null;

  static const _emojis = [
    '✨', '💧', '💪', '📖', '🧘', '🚶', '😴', '🍎', '✍️', '🧹', '🎸', '🌱', //
  ];

  /// Fills everything in from an idea; it can still be changed.
  void _use(Json idea) {
    setState(() {
      for (final k in ['target', 'unit', 'days', 'time']) {
        draft.set(k, null);
      }
      now.addAll(idea);
    });
    box('name').text = idea['name'] as String;
    box('unit').text = idea['unit'] as String? ?? '';
  }

  Future<void> _delete() async {
    final habit = widget.habit!;
    final which = await confirm(
      context,
      title: 'Delete "${habit.name}"?',
      text:
          'Its history goes too. To stop it for now and keep the history, '
          'archive it instead.',
      yes: 'Delete habit',
      other: habit.archived ? null : 'Archive it',
    );
    if (which == null || !mounted) return;
    draft.dropped = true;
    if (which == 1) {
      store.remove(habit, 'Habit deleted');
    } else {
      store.change(habit.id, {'archived': true});
      store.say?.call(
        'Habit archived',
        action: 'Undo',
        onAction: () => store.change(habit.id, {'archived': null}),
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final target = now['target'] as int? ?? 1;
    final days = [for (final d in now['days'] as List? ?? const []) d as int];
    return SheetBody(
      title: _isNew ? 'New habit' : 'Edit habit',
      actions: [
        if (!_isNew)
          DotButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete habit',
            iconColor: TC.danger,
            onTap: _delete,
          ),
      ],
      buttons: [
        Expanded(
          child: PillButton(
            label: _isNew ? 'Add habit' : 'Save',
            icon: _isNew ? Icons.add_rounded : null,
            enabled: now['name'] != null,
            onTap: () => Navigator.pop(context, true),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          nameBox(
            'name',
            'Name, like Read',
            autofocus: _isNew && now['name'] == null,
            maxLength: 80,
          ),
          if (_isNew) ...[
            const FieldLabel('Ideas'),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: habitIdeas.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) => SmallPill(
                  label: habitIdeas[i]['name'] as String,
                  emoji: habitIdeas[i]['emoji'] as String,
                  on: now['name'] == habitIdeas[i]['name'],
                  onTap: () => _use(habitIdeas[i]),
                ),
              ),
            ),
          ],
          const FieldLabel('Icon'),
          EmojiRow(
            key: ValueKey(_isNew ? now['emoji'] : null),
            value: now['emoji'] as String? ?? '✨',
            options: _emojis,
            onPick: (e) => set('emoji', e),
          ),
          const FieldLabel('Colour'),
          ColorRow(
            value: now['color'] as String? ?? 'mint',
            onPick: (c) => set('color', c),
          ),
          const FieldLabel('How much a day'),
          Row(
            children: [
              DotButton(
                icon: Icons.remove_rounded,
                label: 'Less',
                size: 40,
                onTap: target <= 1
                    ? null
                    : () => set('target', target == 2 ? null : target - 1),
              ),
              SizedBox(
                width: 62,
                child: Text(
                  '$target',
                  textAlign: TextAlign.center,
                  style: grotesk(size: 22),
                ),
              ),
              DotButton(
                icon: Icons.add_rounded,
                label: 'More',
                size: 40,
                onTap: target >= 1000 ? null : () => set('target', target + 1),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SheetField(
                  controller: box('unit'),
                  hint: target == 1 ? 'time' : 'times, glasses, min…',
                  maxLength: 20,
                ),
              ),
            ],
          ),
          FieldLabel(
            days.isEmpty || days.length == 7
                ? 'Every day'
                : repeatLabel(Every.weekly, days: days),
          ),
          WeekdayRow(
            days: days.isEmpty ? const [1, 2, 3, 4, 5, 6, 7] : days,
            // All seven is the same as no choice; none at all isn't one.
            onChanged: (d) => set('days', d.length == 7 ? null : d),
          ),
          const SizedBox(height: 8),
          timeRow('time', 'Remind me'),
        ],
      ),
    );
  }
}
