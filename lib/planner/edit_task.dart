import 'package:flutter/material.dart';

import '../shell.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'edit_parts.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

/// Opens a task ([on] the day it was opened from), or a new one that starts
/// with [start].
Future<void> editTask(
  BuildContext context,
  Planner planner, {
  TaskOn? on,
  Json start = const {},
}) => openEditor<Task>(
  context,
  planner.store,
  kind: 'task',
  item: on?.task,
  start: start,
  builder: (draft) => _TaskEditor(planner, draft, on),
);

/// Deletes [on]. A repeating task asks: this day, or every one.
Future<bool> deleteTask(
  BuildContext context,
  PlannerStore store,
  TaskOn on,
) async {
  final task = on.task;
  if (task.repeats && on.day != null) {
    final which = await confirm(
      context,
      title: 'Delete this task?',
      text:
          '"${task.title}" repeats: '
          '${midSentence(repeatLabel(task.repeat.every, days: task.repeat.days, start: task.date))}.',
      yes: 'Only ${midDayLabel(on.day!, store.today)}',
      other: 'Every time',
    );
    if (which == null) return false;
    if (which == 1) {
      store.skipDay(
        task,
        on.day!,
        'Deleted for ${midDayLabel(on.day!, store.today)}',
      );
      return true;
    }
  }
  store.remove(task, 'Task deleted');
  return true;
}

class _TaskEditor extends StatefulWidget {
  const _TaskEditor(this.planner, this.draft, this.on);
  final Planner planner;
  final Draft draft;
  final TaskOn? on;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends EditorState<_TaskEditor> {
  @override
  Draft get draft => widget.draft;
  @override
  Planner get planner => widget.planner;

  bool get _isNew => widget.on == null;

  @override
  DateTime? get openedOn => widget.on?.day;

  /// Whether it's ticked: a repeating one on the day it was opened from.
  bool get _done => repeats
      ? ((now['log'] as Map?)?[_key] ?? 0) != 0
      : now['done_at'] != null;
  String get _key => dayKey(openedOn ?? store.today);

  void _tick(bool done) => setState(() {
    draft.set('doing', null);
    if (repeats) {
      now['log'] = {...?now['log'] as Map?, _key: done ? 1 : 0};
      draft.set('done_at', null);
    } else {
      final at = store.clock().toUtc().toIso8601String();
      draft.set('done_at', done ? at : null);
    }
  });

  @override
  void setRepeat(Every to) {
    final done = _done;
    super.setRepeat(to);
    if (done) _tick(true); // a tick is saved in another field now
  }

  Future<void> _delete() async {
    if (await deleteTask(context, store, widget.on!) && mounted) {
      draft.dropped = true;
      Navigator.pop(context);
    }
  }

  /// A time needs a day, and by default a reminder.
  void _timeSet(int? t) => setState(() {
    if (t == null) return draft.set('remind', null);
    now['date'] ??= dayKey(store.today);
    now['remind'] ??= 0;
  });

  @override
  Widget build(BuildContext context) {
    final on = widget.on;
    final minutes = now['minutes'] as int?;
    final priority = now['priority'] as int? ?? 0;
    return SheetBody(
      title: _isNew ? 'New task' : 'Task',
      actions: [
        if (!_isNew)
          DotButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete task',
            iconColor: TC.danger,
            onTap: _delete,
          ),
      ],
      buttons: [
        if (_isNew)
          Expanded(
            child: PillButton(
              label: 'Add task',
              icon: Icons.add_rounded,
              enabled: now['title'] != null,
              onTap: () => Navigator.pop(context, true),
            ),
          )
        else ...[
          Expanded(
            child: PillButton(
              label: 'Focus on this',
              icon: Icons.timer_outlined,
              style: PillStyle.outline,
              onTap: () {
                Navigator.pop(context);
                planner.timer.start(taskId: on!.task.id);
                planner.go(AppTab.focus);
              },
            ),
          ),
          Expanded(
            child: PillButton(
              label: 'Save',
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_isNew)
                Padding(
                  padding: const EdgeInsets.only(top: 5, right: 4),
                  child: TickBox(
                    done: _done,
                    color: priorityColor(priority),
                    label: _done ? 'Mark as not done' : 'Mark as done',
                    onTap: () => _tick(!_done),
                  ),
                ),
              Expanded(
                child: nameBox(
                  'title',
                  'What needs doing?',
                  autofocus: _isNew,
                  lines: 4,
                ),
              ),
            ],
          ),
          if (!_isNew && on!.task.repeats && repeats && on.day != null)
            _oneDay(on),
          StepsEditor(
            planner: planner,
            steps: PlanStep.list(now['subtasks']),
            title: () => box('title').text,
            onChanged: (steps) =>
                draft.set('subtasks', [for (final s in steps) s.toJson()]),
          ),
          const FieldLabel('When'),
          dayRow(
            'date',
            repeats ? 'Starts' : 'Day',
            canClear: !repeats,
            after: () {
              if (now['date'] == null) {
                setState(
                  () => draft
                    ..set('time', null)
                    ..set('remind', null),
                );
              }
            },
          ),
          timeRow('time', 'Time', after: _timeSet),
          DetailRow(
            icon: Icons.hourglass_empty_rounded,
            label: 'Takes',
            value: minutes == null ? 'Not set' : length(minutes),
            set: minutes != null,
            onTap: (context) async {
              final m = await pickLength(context, minutes: minutes);
              if (m != null && mounted) set('minutes', m == 0 ? null : m);
            },
          ),
          ...repeatRows(),
          if (now['time'] != null) remindRow(),
          const FieldLabel('Details'),
          DetailRow(
            icon: Icons.flag_outlined,
            label: 'Priority',
            value: priorityNames[priority],
            set: priority > 0,
            onTap: (context) async {
              final p = await pickFrom<int>(context, [
                for (final (i, name) in priorityNames.indexed) (i, name),
              ], current: priority);
              if (p != null && mounted) set('priority', p == 0 ? null : p);
            },
          ),
          _listRow(),
          if (store.goals.isNotEmpty) _goalRow(),
          const SizedBox(height: 8),
          _TagsField(
            tags: [for (final t in now['tags'] as List? ?? const []) '$t'],
            onChanged: (tags) => draft.set('tags', tags),
          ),
          const SizedBox(height: 10),
          SheetField(
            controller: box('notes'),
            hint: 'Notes',
            lines: 8,
            maxLength: 5000,
          ),
        ],
      ),
    );
  }

  /// For one day of a repeating task: move or skip only that one.
  Widget _oneDay(TaskOn on) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(
        color: TC.accentTint,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Only ${midDayLabel(on.day!, store.today)}:',
              style: inter(size: 13.5, weight: FontWeight.w600),
            ),
          ),
          TextLink(
            'Move',
            onTap: () async {
              final picked = await pickDay(
                context,
                today: store.today,
                day: on.day,
              );
              if (picked?.day == null || !mounted) return;
              _leave(() {
                final undo = store.moveTask(on, picked!.day);
                store.say?.call(
                  'Moved to ${midDayLabel(picked.day!, store.today)}',
                  action: 'Undo',
                  onAction: undo,
                );
              });
            },
          ),
          TextLink(
            'Skip',
            onTap: () => _leave(
              () => store.skipDay(
                on.task,
                on.day!,
                'Skipped for ${midDayLabel(on.day!, store.today)}',
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Closes, and then does [action] in place of saving this task.
  void _leave(VoidCallback action) {
    final changes = draft.changes;
    if (changes.isNotEmpty) store.change(widget.on!.task.id, changes);
    draft.dropped = true;
    Navigator.pop(context);
    action();
  }

  Widget _listRow() {
    final list = store.list(now['list_id'] as String?);
    return DetailRow(
      icon: Icons.folder_outlined,
      label: 'List',
      value: list == null ? 'No list' : '${list.emoji} ${list.name}',
      set: list != null,
      onTap: (context) async {
        final id = await pickFrom<String>(context, [
          ('', 'No list'),
          for (final l in store.lists) (l.id, '${l.emoji} ${l.name}'),
          ('new', 'New list…'),
        ], current: list?.id ?? '');
        if (id == null || !context.mounted) return;
        if (id != 'new') return set('list_id', id);
        final made = await editList(context, planner);
        if (made != null && mounted) set('list_id', made.id);
      },
    );
  }

  Widget _goalRow() {
    final goal = store.goal(now['goal_id'] as String?);
    return DetailRow(
      icon: Icons.track_changes_rounded,
      label: 'Goal',
      value: goal == null ? 'No goal' : '${goal.emoji} ${goal.title}',
      set: goal != null,
      onTap: (context) async {
        final id = await pickFrom<String>(context, [
          ('', 'No goal'),
          for (final g in store.goals)
            if (g.doneAt == null || g.id == goal?.id)
              (g.id, '${g.emoji} ${g.title}'),
        ], current: goal?.id ?? '');
        if (id != null && mounted) set('goal_id', id);
      },
    );
  }
}

/// Tags as pills: type one and press Enter (or a comma) to add it, tap one to
/// take it away.
class _TagsField extends StatefulWidget {
  const _TagsField({required this.tags, required this.onChanged});
  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_TagsField> createState() => _TagsFieldState();
}

class _TagsFieldState extends State<_TagsField> {
  late List<String> _tags = widget.tags;
  // What's typed counts, also without Enter.
  late final TextEditingController _text = TextEditingController()
    ..addListener(() => widget.onChanged(_with(_text.text)));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _add(); // typed and left without Enter
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The tags and the ones in [typed].
  List<String> _with(String typed) {
    final out = [..._tags];
    for (final t in typed.split(',')) {
      var tag = t.trim().replaceFirst(RegExp('^#+'), '');
      if (tag.length > 30) tag = tag.substring(0, 30);
      if (tag.isEmpty || out.contains(tag) || out.length >= 10) continue;
      out.add(tag);
    }
    return out;
  }

  void _add() {
    if (_text.text.trim().isEmpty || !mounted) return;
    setState(() => _tags = _with(_text.text));
    _text.clear();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_tags.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in _tags)
                SmallPill(
                  label: '#$t',
                  icon: Icons.close_rounded,
                  onTap: () {
                    setState(() => _tags = [..._tags.where((x) => x != t)]);
                    widget.onChanged(_with(_text.text));
                  },
                ),
            ],
          ),
        ),
      if (_tags.length < 10)
        SheetField(
          controller: _text,
          focusNode: _focus,
          hint: 'Add a tag, like work',
          onChanged: (v) {
            if (v.endsWith(',')) _add();
          },
          onSubmitted: (_) {
            _add();
            _focus.requestFocus();
          },
        ),
    ],
  );
}

// -------------------------------------------------------------------- lists

/// Opens a list to change, or a new one. Returns it.
Future<PlanList?> editList(
  BuildContext context,
  Planner planner, {
  PlanList? list,
}) => openEditor<PlanList>(
  context,
  planner.store,
  kind: 'list',
  item: list,
  needs: 'name',
  start: list == null ? const {'emoji': '📋', 'color': 'sky'} : const {},
  builder: (draft) => _ListEditor(planner, draft, list),
);

class _ListEditor extends StatefulWidget {
  const _ListEditor(this.planner, this.draft, this.list);
  final Planner planner;
  final Draft draft;
  final PlanList? list;

  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends EditorState<_ListEditor> {
  @override
  Draft get draft => widget.draft;
  @override
  Planner get planner => widget.planner;

  static const _emojis = [
    '📋', '💼', '🏠', '🛒', '🎓', '💰', '🧳', '💪', '🎨', '❤️', //
  ];

  Future<void> _delete() async {
    final list = widget.list!;
    final inIt = store.tasks.where((t) => t.listId == list.id).length;
    if (inIt > 0) {
      final ok = await confirm(
        context,
        title: 'Delete "${list.name}"?',
        text:
            'Its ${count(inIt, 'task')} will stay, '
            'without a list.',
        yes: 'Delete list',
      );
      if (ok == null || !mounted) return;
    }
    draft.dropped = true;
    store.remove(list, 'List deleted');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SheetBody(
    title: widget.list == null ? 'New list' : 'List',
    actions: [
      if (widget.list != null)
        DotButton(
          icon: Icons.delete_outline_rounded,
          label: 'Delete list',
          iconColor: TC.danger,
          onTap: _delete,
        ),
    ],
    buttons: [
      Expanded(
        child: PillButton(
          label: widget.list == null ? 'Add list' : 'Save',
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
          'Name, like Work',
          autofocus: widget.list == null,
          maxLength: 40,
        ),
        const FieldLabel('Icon'),
        EmojiRow(
          value: now['emoji'] as String? ?? '📋',
          options: _emojis,
          onPick: (e) => set('emoji', e),
        ),
        const FieldLabel('Colour'),
        ColorRow(
          value: now['color'] as String? ?? 'sky',
          onPick: (c) => set('color', c),
        ),
      ],
    ),
  );
}
