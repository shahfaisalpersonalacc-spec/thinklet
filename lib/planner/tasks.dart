// All tasks: by day, by list, or on a board to drag them across.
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
import 'quick_add.dart';
import 'rows.dart';
import 'store.dart';
import 'time_grid.dart';
import 'ui.dart';

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.planner, this.bottom = 20});
  final Planner planner;
  final double bottom;

  /// What to open with: a list's id, "today", "upcoming", "all" or "done".
  static void show(String what) => _TasksPageState._show = what;

  @override
  State<TasksPage> createState() => _TasksPageState();
}

/// Tasks under one heading.
typedef _Group = ({
  String title,
  List<TaskOn> tasks,
  bool showDay,
  Color? color,
});

class _TasksPageState extends State<TasksPage> {
  // What's shown stays while the app is open.
  static var _show = 'today'; // or upcoming, all, done, or a list's id
  static var _board = false;
  final _long = <String>{}; // groups shown to their end

  Planner get _planner => widget.planner;
  PlannerStore get _store => _planner.store;
  PlanList? get _list => _store.list(_show);

  void _pick(String show) => setState(() {
    _show = show;
    _long.clear();
  });

  /// Open tasks of what's shown.
  List<TaskOn> get _open {
    final today = _store.today;
    return [
      for (final t in _store.open)
        if (switch (_show) {
          'today' => t.day != null && !t.day!.isAfter(today),
          'upcoming' => t.day != null && t.day!.isAfter(today),
          'all' => true,
          'done' => false,
          final id => t.task.listId == id,
        })
          t,
    ];
  }

  /// Finished ones, newest first.
  List<TaskOn> get _done {
    final today = _store.today;
    final since = switch (_show) {
      'today' => today,
      'done' => addDays(today, -30),
      _ => addDays(today, -7),
    };
    if (_show == 'upcoming') return const [];
    return [
      for (final t in _store.doneSince(since))
        if (_list == null || t.task.listId == _show) t,
    ];
  }

  @override
  Widget build(BuildContext context) => WhenLoaded(
    store: _store,
    builder: (_) {
      // The list was deleted, here or on another device.
      if (_list == null &&
          !const ['today', 'upcoming', 'all', 'done'].contains(_show)) {
        _show = 'all';
      }
      return PageScroll(
        name: 'tasks',
        store: _store,
        bottom: widget.bottom,
        add: (
          label: 'Add a task or an event',
          onTap: () =>
              quickAdd(context, _planner, day: _addOn, listId: _list?.id),
        ),
        builder: (_, width) => CardColumn([
          _blocks(big: hasSide(width)),
          _filters(width),
          if (_board)
            _boardView(width)
          else if (hasSide(width))
            CardColumns(
              [_listView(width - 340 - gap), _side()],
              fixed: const [null, 340],
            )
          else
            CardColumn(_listView(width)),
        ]),
      );
    },
  );

  // --------------------------------------------------------------------- top

  /// Three solid blocks with the numbers that matter.
  Widget _blocks({required bool big}) {
    final late = _store.overdue.length;
    final week = _store.doneSince(weekStart(_store.today)).length;
    return Row(
      children: [
        for (final (i, (n, label, color, show)) in [
          (_store.open.length, 'To do', 'sky', 'all'),
          (late, 'Late', 'peach', 'today'),
          (week, 'Done this week', 'mint', 'done'),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Pressable(
              onTap: () => _pick(show),
              label: '$n $label',
              radius: 20,
              lift: false,
              child: Container(
                height: big ? 92 : 72,
                padding: EdgeInsets.symmetric(horizontal: big ? 20 : 14),
                decoration: BoxDecoration(
                  color: Pastel.of(color).vivid,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$n',
                        style: grotesk(
                          size: big ? 32 : 25,
                          height: 1.15,
                          color: Pastel.ink,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: inter(
                            size: big ? 14 : 12.5,
                            weight: FontWeight.w600,
                            color: const Color(0xC717171F),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _filters(double width) {
    final open = _store.open;
    final today = _store.today;
    int of(bool Function(TaskOn) which) => open.where(which).length;
    final side = pageSide(width + 1);
    return Row(
      children: [
        Expanded(
          child: SideScroll(
            side: 0,
            space: 7,
            children: [
              for (final (show, label, count) in [
                (
                  'today',
                  'Today',
                  of((t) => t.day != null && !t.day!.isAfter(today)),
                ),
                (
                  'upcoming',
                  'Upcoming',
                  of((t) => t.day != null && t.day!.isAfter(today)),
                ),
                ('all', 'All', open.length),
                ('done', 'Done', null),
              ])
                SmallPill(
                  label: label,
                  count: count,
                  on: _show == show,
                  onTap: () => _pick(show),
                ),
              for (final l in _store.lists)
                SmallPill(
                  label: l.name,
                  emoji: l.emoji,
                  count: of((t) => t.task.listId == l.id),
                  on: _show == l.id,
                  onTap: () => _pick(l.id),
                ),
              SmallPill(
                label: 'List',
                icon: Icons.add_rounded,
                onTap: () async {
                  final l = await editList(context, _planner);
                  if (l != null && mounted) _pick(l.id);
                },
              ),
            ],
          ),
        ),
        SizedBox(width: side / 2),
        if (_list case final l?) ...[
          DotButton(
            icon: Icons.edit_outlined,
            label: 'Change the list ${l.name}',
            onTap: () => editList(context, _planner, list: l),
          ),
          const SizedBox(width: 6),
        ],
        if (width < 700)
          DotButton(
            icon: _board
                ? Icons.format_list_bulleted_rounded
                : Icons.view_kanban_outlined,
            label: _board ? 'Show as a list' : 'Show as a board',
            size: 38,
            onTap: () => setState(() => _board = !_board),
          )
        else
          PillTabs(
            value: _board,
            height: 38,
            options: const [(false, 'List'), (true, 'Board')],
            onPick: (v) => setState(() => _board = v),
          ),
      ],
    );
  }

  /// Beside the list: a month to add things to, and how the week went.
  List<Widget> _side() {
    final today = _store.today, monday = weekStart(today);
    final done = [
      for (var i = 0; i < 7; i++)
        _store
            .doneSince(monday)
            .where((t) => sameDay(_store.doneDay(t), addDays(monday, i)))
            .length,
    ];
    return [
      PanelCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonthPicker(
              day: null,
              today: today,
              marks: _store.marksOn,
              onPick: (d) => quickAdd(context, _planner, day: d),
            ),
            const SizedBox(height: 8),
            Text(
              'Pick a day to add a task for it.',
              textAlign: TextAlign.center,
              style: inter(size: 12.5, color: TC.muted),
            ),
          ],
        ),
      ),
      TitledCard(
        title: 'Done this week',
        child: ColumnChart(
          values: done,
          label: (i) => weekdayNames[i].substring(0, 1),
          tip: (i) => '${weekdayNames[i]}: ${count(done[i], 'task')}',
          idle: 'Tasks done each day',
          color: 'mint',
          highlight: today.weekday - 1,
        ),
      ),
    ];
  }

  /// The day of what's added here when it names none, so that it shows up.
  DateTime? get _addOn => switch (_show) {
    'today' => _store.today,
    'upcoming' => addDays(_store.today, 1),
    _ => null,
  };

  Widget get _add => QuickAddField(
    planner: _planner,
    day: _addOn,
    listId: _list?.id,
    hint: _show == 'upcoming'
        ? 'Add a task for tomorrow'
        : QuickAddField.example,
  );

  // -------------------------------------------------------------------- list

  List<_Group> get _groups {
    final today = _store.today;
    if (_show == 'done') {
      final done = _done;
      _Group of(String title, bool Function(DateTime) when) => (
        title: title,
        tasks: [...done.where((t) => when(dayOf(_store.doneDay(t))))],
        showDay: false,
        color: null,
      );
      final monday = weekStart(today), yesterday = addDays(today, -1);
      return [
        of('Done today', (d) => sameDay(d, today)),
        of('Yesterday', (d) => sameDay(d, yesterday)),
        of(
          'Earlier this week',
          (d) => d.isBefore(yesterday) && !d.isBefore(monday),
        ),
        of('Before that', (d) => d.isBefore(yesterday) && d.isBefore(monday)),
      ];
    }
    final open = _open;
    final sunday = addDays(weekStart(today), 6);
    _Group of(
      String title,
      bool Function(DateTime?) when, {
      bool showDay = false,
      Color? color,
    }) => (
      title: title,
      tasks: [...open.where((t) => when(t.day))],
      showDay: showDay,
      color: color,
    );
    bool later(DateTime? d, int from) =>
        d != null && daysBetween(today, d) >= from;
    return [
      of(
        'Late',
        (d) => d != null && d.isBefore(today),
        showDay: true,
        color: TC.danger,
      ),
      of('Today', (d) => d != null && sameDay(d, today)),
      of('Tomorrow', (d) => d != null && daysBetween(today, d) == 1),
      of('This week', (d) => later(d, 2) && !d!.isAfter(sunday), showDay: true),
      of('Later', (d) => later(d, 2) && d!.isAfter(sunday), showDay: true),
      of('No date', (d) => d == null),
      (
        title: _show == 'today' ? 'Done today' : 'Done lately',
        tasks: _done,
        showDay: false,
        color: null,
      ),
    ];
  }

  List<Widget> _listView(double width) {
    final groups = [..._groups.where((g) => g.tasks.isNotEmpty)];
    final open = _open;
    final cards = [for (final g in groups) _groupCard(g)];
    final empty = open.isEmpty && _show != 'done' || groups.isEmpty;
    return [
      if (_show != 'done') _add,
      if (empty)
        PanelCard(
          child: switch (_show) {
            'done' => const EmptyState(
              title: 'Nothing finished yet',
              text: 'What you tick off shows up here for a month.',
              prop: Prop.flag,
              color: 'mint',
            ),
            'today' when groups.isNotEmpty => const EmptyState(
              title: 'All done for today!',
              text: 'Enjoy the rest of your day, or plan tomorrow.',
              mood: Mood.party,
              color: 'mint',
            ),
            'today' => const EmptyState(
              title: 'Nothing for today',
              text: 'Type a task above. "Pay rent on Friday" works too.',
              prop: Prop.pencil,
              color: 'mint',
            ),
            'upcoming' => const EmptyState(
              title: 'Nothing coming up',
              text: 'Add a day to a task, like "Dentist on Friday 4pm".',
              color: 'sky',
            ),
            _ => EmptyState(
              title: _list == null
                  ? 'No tasks yet'
                  : 'Nothing in ${_list!.name}',
              text: 'Type your first task above and press Enter.',
              prop: Prop.pencil,
            ),
          },
        ),
      if (width < 880 || cards.length < 2)
        ...cards
      else
        CardColumns(_balance(cards, groups)),
    ];
  }

  /// Shares the cards out over two columns of about the same height, in
  /// order.
  List<List<Widget>> _balance(List<Widget> cards, List<_Group> groups) {
    int rows(_Group g) => 1 + g.tasks.length.clamp(0, _most);
    final all = groups.fold(0, (sum, g) => sum + rows(g));
    final left = <Widget>[], right = <Widget>[];
    var n = 0;
    for (final (i, c) in cards.indexed) {
      final mine = rows(groups[i]);
      (i == 0 || n + mine / 2 <= all / 2 ? left : right).add(c);
      n += mine;
    }
    return [left, right];
  }

  static const _most = 12;

  Widget _groupCard(_Group g) {
    final all = _long.contains(g.title) || g.tasks.length <= _most + 1;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text.rich(
                      TextSpan(
                        text: g.title,
                        children: [
                          TextSpan(
                            text: '  ${g.tasks.length}',
                            style: inter(
                              size: 14,
                              weight: FontWeight.w700,
                              color: TC.muted,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: grotesk(size: 17, color: g.color),
                    ),
                  ),
                ),
                if (g.title == 'Late')
                  TextLink(
                    'Move to today',
                    onTap: () => _store.moveToToday(g.tasks),
                  ),
              ],
            ),
          ),
          for (final t in all ? g.tasks : g.tasks.take(_most))
            TaskRow(planner: _planner, on: t, showDay: g.showDay),
          if (!all)
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                'Show ${g.tasks.length - _most} more',
                onTap: () => setState(() => _long.add(g.title)),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------- board

  Widget _boardView(double width) {
    final open = _open;
    final columns = [
      _column(0, 'To do', 'sky', [...open.where((t) => !t.task.doing)]),
      _column(1, 'In progress', 'butter', [...open.where((t) => t.task.doing)]),
      _column(2, 'Done', 'mint', _done),
    ];
    if (width >= 700) {
      return EvenRow(space: gap, columns: 3, children: columns);
    }
    return SideScroll(
      side: 0,
      space: 12,
      children: [
        for (final c in columns) SizedBox(width: width * .82, child: c),
      ],
    );
  }

  /// Puts [t] in column [to].
  void _put(TaskOn t, int to) {
    if (to == 2) {
      if (!t.done) _store.toggle(t);
      return;
    }
    if (t.done) _store.toggle(t);
    if (t.task.doing != (to == 1)) {
      _store.change(t.task.id, {'doing': to == 1 ? true : null});
    }
  }

  Widget _column(int n, String title, String color, List<TaskOn> tasks) {
    final tone = Pastel.of(color);
    final all = _long.contains(title) || tasks.length <= _most + 1;
    return DragTarget<Moved>(
      onAcceptWithDetails: (x) {
        if (x.data.item case final Task t) _put(TaskOn(t, x.data.day), n);
      },
      builder: (_, over, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minHeight: 320),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: over.isEmpty ? TC.card : TC.accentTint,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: TC.edge),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: tone.vivid,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(
                        size: 14.5,
                        weight: FontWeight.w800,
                        color: Pastel.ink,
                      ),
                    ),
                  ),
                  Text(
                    '${tasks.length}',
                    style: inter(
                      size: 14,
                      weight: FontWeight.w800,
                      color: const Color(0xB317171F),
                    ),
                  ),
                ],
              ),
            ),
            if (n == 0) ...[const SizedBox(height: 8), _add],
            for (final t in all ? tasks : tasks.take(_most))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DragItem(data: Moved(t.task, t.day), child: _card(t, n)),
              ),
            if (!all)
              Align(
                alignment: Alignment.centerLeft,
                child: TextLink(
                  'Show ${tasks.length - _most} more',
                  onTap: () => setState(() => _long.add(title)),
                ),
              ),
            if (tasks.isEmpty && n > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DashedBox(
                  text: n == 1
                      ? 'Drag what you are working on here'
                      : 'Drag finished tasks here',
                  icon: null,
                  height: 84,
                  onTap: null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(TaskOn t, int column) {
    final task = t.task;
    final look = taskLook(task, _store);
    final late = t.day != null && t.day!.isBefore(_store.today) && !t.done;
    final steps = task.subtasks;
    final details = [
      if (t.day != null && column != 2)
        TextSpan(
          text: dayLabel(t.day!, _store.today),
          style: late
              ? TextStyle(color: TC.danger, fontWeight: FontWeight.w600)
              : null,
        ),
      if (task.time != null) TextSpan(text: clock(task.time!)),
      if (_store.list(task.listId) case final l? when l.id != _show)
        TextSpan(text: l.name),
      if (steps.isNotEmpty)
        TextSpan(
          text: '${steps.where((s) => s.done).length}/${steps.length} steps',
        ),
    ];
    return Pressable(
      onTap: () => editTask(context, _planner, on: t),
      label: 'Open ${task.title}',
      whole: false,
      radius: 18,
      lift: false,
      pressScale: .985,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        decoration: BoxDecoration(
          color: TC.bg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Opacity(
              opacity: t.done ? .5 : 1,
              child: EmojiTile(look.emoji, color: look.color, size: 36),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style:
                        inter(
                          size: 14,
                          height: 1.3,
                          weight: FontWeight.w600,
                          color: t.done ? TC.muted : TC.ink,
                        ).copyWith(
                          decoration: t.done
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: TC.muted,
                        ),
                  ),
                  if (details.isNotEmpty)
                    Text.rich(
                      TextSpan(children: dotted(details)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(size: 12, height: 1.5, color: TC.muted),
                    ),
                ],
              ),
            ),
            if (column == 0)
              DotButton(
                icon: Icons.play_arrow_rounded,
                label: 'Start ${task.title}',
                size: 30,
                color: Colors.transparent,
                iconColor: TC.muted,
                onTap: () => _put(t, 1),
              ),
            TickBox(
              done: t.done,
              size: 22,
              color: priorityColor(task.priority),
              label: t.done
                  ? 'Mark ${task.title} as not done'
                  : 'Mark ${task.title} as done',
              onTap: () => _store.toggle(t),
            ),
          ],
        ),
      ),
    );
  }
}
