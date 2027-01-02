// Search, from its button or with Ctrl / Cmd + K: finds tasks, events,
// habits, goals, notes and pages, and starts new ones.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'notes/note.dart';
import 'phone_text.dart';
import 'planner/editors.dart';
import 'planner/format.dart';
import 'planner/habits.dart';
import 'planner/models.dart';
import 'planner/planner.dart';
import 'planner/quick_add.dart';
import 'planner/quick_parse.dart';
import 'planner/rows.dart';
import 'planner/store.dart';
import 'planner/tasks.dart';
import 'planner/think.dart';
import 'planner/ui.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets/common.dart';

Future<void> openSearch(
  BuildContext context,
  Planner planner, {
  required Future<List<Note>> Function(String words) findNotes,
  required ValueChanged<Note> openNote,
  required VoidCallback newNote,
  required VoidCallback signOut,
}) async {
  final picked = await openSheet<VoidCallback>(
    context,
    width: 620,
    builder: (_) => _Search(
      page: context,
      planner: planner,
      findNotes: findNotes,
      openNote: openNote,
      newNote: newNote,
      signOut: signOut,
    ),
  );
  picked?.call();
}

/// One line of the results.
typedef _Hit = ({
  String? emoji,
  IconData? icon,
  String color,
  String title,
  String more,
  VoidCallback open,
});

class _Search extends StatefulWidget {
  const _Search({
    required this.page,
    required this.planner,
    required this.findNotes,
    required this.openNote,
    required this.newNote,
    required this.signOut,
  });
  final BuildContext page; // what's picked opens over it
  final Planner planner;
  final Future<List<Note>> Function(String words) findNotes;
  final ValueChanged<Note> openNote;
  final VoidCallback newNote;
  final VoidCallback signOut; // the sign-in ran out

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final _text = TextEditingController();
  final _keys = <int, GlobalKey>{};
  Timer? _wait;
  List<Note> _notes = const [];
  String _notesFor = ''; // what [_notes] are the answer to
  bool _finding = false;
  int _at = 0; // the line Enter opens

  Planner get _planner => widget.planner;
  PlannerStore get _store => _planner.store;
  String get _words => _text.text.trim();

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _wait?.cancel();
    setState(() {
      _at = 0;
      _finding = _words.length > 1;
      if (_words.length < 2) _notes = const [];
    });
    if (_finding) _wait = Timer(const Duration(milliseconds: 250), _askNotes);
  }

  /// Notes live on the server, so they're looked for there.
  Future<void> _askNotes() async {
    final words = _words;
    var notes = const <Note>[];
    try {
      notes = await widget.findNotes(words);
    } on AuthExpired {
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.pop(context, widget.signOut);
      }
      return;
    } on ApiException {
      // No connection: what's on this device is still found.
    }
    if (!mounted || words != _words) return;
    setState(() {
      _notes = notes;
      _notesFor = words;
      _finding = false;
    });
  }

  // ---------------------------------------------------------------- results

  List<(String, List<_Hit>)> get _groups {
    final words = _words.toLowerCase();
    final make = _make(), pages = _pages();
    if (words.isEmpty) return [('New', make), ('Go to', pages)];
    bool fits(_Hit h) => h.title.toLowerCase().contains(words);
    final found = _store.search(words).take(24);
    final open = {for (final t in _store.open) t.task.id: t};
    return [
      for (final (name, hits) in [
        (
          'Tasks',
          [
            for (final x in found)
              if (x is Task) _task(x, open[x.id]),
          ],
        ),
        (
          'Calendar',
          [
            for (final x in found)
              if (x is Event) _event(x),
          ],
        ),
        (
          'Habits and goals',
          [
            for (final x in found)
              if (x is Habit)
                _habit(x)
              else if (x is Goal)
                _goal(x)
              else if (x is PlanList)
                _list(x),
          ],
        ),
        if (_notesFor.isNotEmpty)
          ('Notes', [for (final n in _notes.take(12)) _note(n)]),
        ('Go to', [...pages.where(fits), ...make.where(fits)]),
        ('New', [_add()]),
      ])
        if (hits.isNotEmpty) (name, hits),
    ];
  }

  static _Hit _hit(
    String title,
    VoidCallback open, {
    String? emoji,
    IconData? icon,
    String color = 'lilac',
    String more = '',
  }) => (
    emoji: emoji,
    icon: icon,
    color: color,
    title: title,
    more: more,
    open: open,
  );

  List<_Hit> _make() {
    final page = widget.page;
    return [
      _hit(
        'New task',
        () => quickAdd(page, _planner, day: _store.today),
        icon: Icons.check_circle_outline_rounded,
        color: 'mint',
      ),
      _hit(
        'New event',
        () => quickAdd(page, _planner, day: _store.today, event: true),
        icon: Icons.event_rounded,
        color: 'sky',
      ),
      _hit(
        'New habit',
        () => editHabit(page, _planner),
        icon: Icons.eco_outlined,
        color: 'butter',
      ),
      _hit(
        'New goal',
        () => editGoal(page, _planner),
        icon: Icons.flag_outlined,
        color: 'pink',
      ),
      _hit(
        'New note',
        widget.newNote,
        icon: Icons.note_add_outlined,
        color: 'peach',
      ),
      if (_planner.ai != null)
        _hit(
          'Plan with Thinklet',
          () => planThoughts(page, _planner),
          icon: Icons.auto_awesome_rounded,
        ),
    ];
  }

  List<_Hit> _pages() => [
    for (final t in AppTab.values)
      _hit(t.label, () => _planner.go(t), icon: t.filled, color: t.color),
  ];

  /// The words as a new task.
  _Hit _add() {
    final q = parseQuickAdd(_words, _store.clock());
    final task = taskFrom(q, _store);
    final more = understood(q, _store);
    return _hit(
      'Add "${q.title.isEmpty ? _words : q.title}" as a task',
      () {
        _store.add<Task>('task', {
          ...task,
          if (q.title.isEmpty) 'title': _words,
        });
        _store.say?.call('Task added');
      },
      icon: Icons.add_rounded,
      color: 'mint',
      more: more.map((m) => m.$2).join('  ·  '),
    );
  }

  /// [next]: the day it's for, when it's still open.
  _Hit _task(Task t, TaskOn? next) {
    final look = taskLook(t, _store);
    final on = next ?? TaskOn(t, t.date);
    return _hit(
      t.title,
      () => editTask(widget.page, _planner, on: on),
      emoji: look.emoji,
      color: look.color,
      more: next == null
          ? 'Done'
          : [
              on.day == null ? 'No date' : dayLabel(on.day!, _store.today),
              if (t.time != null) clock(t.time!),
            ].join(', '),
    );
  }

  _Hit _event(Event e) {
    final day = e.isOn(_store.today)
        ? _store.today
        : e.repeat.next(e.date, _store.today) ?? e.date;
    return _hit(
      e.title,
      () => editEvent(widget.page, _planner, event: e, day: day),
      emoji: lookFor(e.title)?.emoji ?? '📅',
      color: e.color,
      more: [
        dayLabel(day, _store.today),
        if (e.start != null) clock(e.start!),
      ].join(', '),
    );
  }

  _Hit _habit(Habit h) => _hit(
    h.name,
    () => showHabit(widget.page, _planner, h.id),
    emoji: h.emoji,
    color: h.color,
    more: h.archived ? 'Paused habit' : 'Habit',
  );

  _Hit _goal(Goal g) => _hit(
    g.title,
    () => editGoal(widget.page, _planner, goal: g),
    emoji: g.emoji,
    color: g.color,
    more: g.doneAt != null ? 'Reached' : 'Goal',
  );

  _Hit _list(PlanList l) => _hit(
    l.name,
    () {
      TasksPage.show(l.id);
      _planner.go(AppTab.tasks);
    },
    emoji: l.emoji,
    color: l.color,
    more: 'List',
  );

  _Hit _note(Note n) {
    final text = (n.checklist ? ChecklistItem.plain(n.body) : n.body).trim();
    final line = text.split('\n').first;
    return _hit(
      n.title.trim().isNotEmpty
          ? n.title
          : line.isEmpty
          ? 'Untitled note'
          : line,
      () => widget.openNote(n),
      icon: Icons.book_outlined,
      color: 'butter',
      more: n.title.trim().isEmpty ? '' : line,
    );
  }

  // ------------------------------------------------------------------- page

  void _move(int by, int of) {
    if (of == 0) return;
    setState(() => _at = (_at + by) % of);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_keys[_at]?.currentContext case final c?) {
        Scrollable.ensureVisible(c, alignment: .5);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final all = [for (final (_, hits) in groups) ...hits];
    final at = _at.clamp(0, all.length - 1);
    final height = MediaQuery.sizeOf(context).height;
    var i = 0;
    return SizedBox(
      height: height < 700 ? height * .84 : 560,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: TC.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          _move(1, all.length),
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          _move(-1, all.length),
                    },
                    child: TextField(
                      contextMenuBuilder: textMenu,
                      controller: _text,
                      autofocus: true,
                      onChanged: _typed,
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => Navigator.pop(context, all[at].open),
                      style: inter(size: 17),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Search or add something…',
                        hintStyle: inter(size: 17, color: TC.muted),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                DotButton(
                  icon: Icons.close_rounded,
                  label: 'Close search',
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: TC.line),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (name, hits) in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 9, 10, 5),
                      child: Text(name, style: capsLabel()),
                    ),
                    for (final h in hits) _line(h, i++, at),
                  ],
                  if (_finding)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(child: Loader()),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(_Hit h, int i, int at) {
    final on = i == at;
    return Semantics(
      key: _keys[i] ??= GlobalKey(),
      selected: on,
      child: Pressable(
        onTap: () => Navigator.pop(context, h.open),
        label: h.more.isEmpty ? h.title : '${h.title}, ${h.more}',
        radius: 16,
        lift: false,
        pressScale: .99,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: on ? TC.track : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                if (h.emoji case final e?)
                  EmojiTile(e, color: h.color, size: 36)
                else
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Pastel.of(h.color).soft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(h.icon, size: 19, color: Pastel.ink),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    h.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(size: 15, weight: FontWeight.w600),
                  ),
                ),
                if (h.more.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: Text(
                      h.more,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: inter(size: 13, color: TC.muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
