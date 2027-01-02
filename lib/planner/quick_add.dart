// Adding something by typing it the way you'd say it: "Dentist tomorrow 5pm".
import 'package:flutter/material.dart';

import '../phone_text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'editors.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'quick_parse.dart';
import 'rows.dart';
import 'store.dart';
import 'think.dart';
import 'ui.dart';

/// The task a typed line stands for. [day] is for a line that names none. A
/// tag that is a list's name ("#work") puts it in that list.
Json taskFrom(QuickAdd q, PlannerStore store, {DateTime? day, String? listId}) {
  final tags = [...q.tags];
  String plain(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
  for (final l in store.lists) {
    final at = tags.indexWhere((t) => plain(t) == plain(l.name));
    if (at < 0) continue;
    listId = l.id;
    tags.removeAt(at);
    break;
  }
  final on = q.day ?? day;
  final title = q.title.length > 300 ? q.title.substring(0, 300) : q.title;
  return {
    'title': title,
    if (on != null) 'date': dayKey(on),
    if (q.time != null && on != null) ...{
      'time': timeKey(q.time!),
      'remind': 0,
    },
    'minutes': ?q.minutes,
    if (q.priority > 0) 'priority': q.priority,
    if (tags.isNotEmpty)
      'tags': [
        for (final t in tags.take(10)) t.length > 30 ? t.substring(0, 30) : t,
      ],
    'list_id': ?listId,
    if (q.every != Every.none) 'repeat': q.every.name,
    if (q.days.isNotEmpty) 'days': q.days,
  };
}

/// The event a typed line stands for.
Json eventFrom(QuickAdd q, PlannerStore store, {DateTime? day}) {
  final on = q.day ?? day ?? store.today;
  final title = q.title.length > 300 ? q.title.substring(0, 300) : q.title;
  return {
    'title': title,
    'date': dayKey(on),
    'color': lookFor(title)?.color ?? 'lilac',
    if (q.time case final time?) ...{
      ...eventHours(on, time, q.minutes ?? 60),
      'remind': 10,
    },
    if (q.every != Every.none) 'repeat': q.every.name,
    if (q.days.isNotEmpty) 'days': q.days,
  };
}

/// What a typed line was understood as, in short pieces.
List<(IconData, String)> understood(QuickAdd q, PlannerStore store) => [
  if (q.day != null) (Icons.event_rounded, dayLabel(q.day!, store.today)),
  if (q.time != null)
    (
      Icons.schedule_rounded,
      q.minutes == null
          ? clock(q.time!)
          : clockSpan(q.time!, q.time! + q.minutes!),
    )
  else if (q.minutes != null)
    (Icons.hourglass_empty_rounded, length(q.minutes!)),
  if (q.every != Every.none)
    (Icons.repeat_rounded, repeatLabel(q.every, days: q.days, start: q.day)),
  if (q.priority > 0) (Icons.flag_rounded, priorityNames[q.priority]),
  for (final t in q.tags) (Icons.tag_rounded, t),
];

/// A line at the top of a list to add tasks with, one after the other.
class QuickAddField extends StatefulWidget {
  const QuickAddField({
    super.key,
    required this.planner,
    this.day,
    this.listId,
    this.hint = example,
  });
  static const example = 'Add a task, e.g. Call Sam 5pm';

  final Planner planner;
  final DateTime? day;
  final String? listId;
  final String hint;

  @override
  State<QuickAddField> createState() => _QuickAddFieldState();
}

class _QuickAddFieldState extends State<QuickAddField> {
  late final _text = widget.planner.typed('line');
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  PlannerStore get _store => widget.planner.store;
  QuickAdd get _parsed =>
      parseQuickAdd(_text.text, _store.clock(), chosen: widget.day);

  Json get _fields =>
      taskFrom(_parsed, _store, day: widget.day, listId: widget.listId);

  void _add() {
    if (_text.text.trim().isEmpty) return;
    final fields = _fields;
    _store.add<Task>('task', fields);
    _text.clear();
    _focus.requestFocus(); // ready for the next one
    // Somewhere else than this list: say where it went.
    final day = parseDay(fields['date']);
    if (widget.day != null && day != null && !sameDay(day, widget.day!)) {
      _store.say?.call('Added for ${midDayLabel(day, _store.today)}');
    }
  }

  Future<void> _more() async {
    final fields = _text.text.trim().isEmpty
        ? <String, dynamic>{
            if (widget.day != null) 'date': dayKey(widget.day!),
            'list_id': ?widget.listId,
          }
        : _fields;
    _text.clear();
    await editTask(context, widget.planner, start: fields);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_text, _focus]),
    builder: (context, _) {
      final typed = _text.text.trim().isNotEmpty;
      final parts = typed ? understood(_parsed, _store) : const <Never>[];
      return AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: TC.track,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _focus.hasFocus ? TC.accent : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 13),
                Icon(
                  Icons.add_rounded,
                  size: 21,
                  color: typed || _focus.hasFocus ? TC.accent : TC.muted,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    contextMenuBuilder: textMenu,
                    controller: _text,
                    focusNode: _focus,
                    maxLength: 400,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    style: inter(size: 15),
                    decoration: InputDecoration(
                      isDense: true,
                      counterText: '',
                      border: InputBorder.none,
                      hintText: widget.hint,
                      hintMaxLines: 1,
                      hintStyle: inter(
                        size: 15,
                        color: TC.muted,
                      ).copyWith(overflow: TextOverflow.ellipsis),
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                if (typed)
                  DotButton(
                    icon: Icons.arrow_upward_rounded,
                    label: 'Add task',
                    size: 34,
                    color: TC.fill,
                    iconColor: TC.onBerry,
                    onTap: _add,
                  )
                else
                  DotButton(
                    icon: Icons.tune_rounded,
                    label: 'New task with details',
                    size: 34,
                    color: Colors.transparent,
                    iconColor: TC.muted,
                    onTap: _more,
                  ),
                const SizedBox(width: 7),
              ],
            ),
            if (parts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 11),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (icon, text) in parts) Understood(icon, text),
                    TextLink('More…', onTap: _more),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// One piece of a typed line that was understood.
class Understood extends StatelessWidget {
  const Understood(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    height: 28,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: TC.accentTint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: TC.purple),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: inter(size: 12.5, weight: FontWeight.w600, color: TC.purple),
          ),
        ),
      ],
    ),
  );
}

/// The "+" button's sheet: a task or an event from one line, or the way to a
/// habit, a goal and a plan from Claude.
Future<void> quickAdd(
  BuildContext context,
  Planner planner, {
  DateTime? day,
  String? listId,
  bool event = false,
}) => openSheet(
  context,
  builder: (_) => _QuickAddSheet(planner, day, listId, event),
);

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet(this.planner, this.day, this.listId, this.event);
  final Planner planner;
  final DateTime? day;
  final String? listId;
  final bool event;

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  late final _text = widget.planner.typed('sheet');
  final _focus = FocusNode();
  late bool _event = widget.event;
  late String? _listId = widget.listId;
  String? _added; // what was just added; the page's messages are behind this

  /// Picked with the pills; they win over what the line says.
  final _picked = <String, dynamic>{};

  PlannerStore get _store => widget.planner.store;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  QuickAdd get _parsed =>
      parseQuickAdd(_text.text, _store.clock(), chosen: widget.day);

  Json get _fields {
    final q = _parsed;
    if (_event) {
      // Onto the line itself, so that the end moves along.
      q.day = parseDay(_picked['date']) ?? q.day;
      q.time = parseTime(_picked['time']) ?? q.time;
      if (_picked.containsKey('repeat')) {
        q.every = Repeat.fromJson(_picked).every;
        q.days = const [];
      }
      return eventFrom(q, _store, day: widget.day);
    }
    final out = taskFrom(q, _store, day: widget.day, listId: _listId);
    for (final MapEntry(:key, :value) in _picked.entries) {
      if (key == 'time' && value != null) {
        out['date'] ??= dayKey(_store.today);
        out['remind'] ??= 0;
      }
      out[key] = value;
    }
    if (out['date'] == null) {
      // No day: then no time or repeat either.
      for (final k in ['time', 'remind', 'repeat', 'days']) {
        out.remove(k);
      }
    }
    return out..removeWhere((_, v) => v == null);
  }

  void _add() {
    if (_text.text.trim().isEmpty) return;
    final fields = _fields;
    final day = parseDay(fields['date']);
    _store.add(_event ? 'event' : 'task', fields);
    setState(() {
      _added = [
        _event ? 'Event added' : 'Task added',
        if (day != null) 'for ${midDayLabel(day, _store.today)}',
      ].join(' ');
      _text.clear();
      _picked.clear();
    });
    _focus.requestFocus();
  }

  /// Closes this and opens something else, which takes over what was typed.
  void _instead(void Function(BuildContext context) open) {
    final nav = Navigator.of(context);
    _text.clear();
    nav.pop();
    open(nav.context);
  }

  void _more() {
    final fields = _fields;
    if (_text.text.trim().isEmpty) fields.remove('title');
    _instead(
      (context) => _event
          ? editEvent(
              context,
              widget.planner,
              day: parseDay(fields['date']),
              // All day, unless it has hours.
              start: {'start': null, 'end': null, 'remind': null, ...fields},
            )
          : editTask(context, widget.planner, start: fields),
    );
  }

  void _habit() {
    final q = _parsed;
    _instead(
      (context) => editHabit(
        context,
        widget.planner,
        start: {
          if (q.title.isNotEmpty) 'name': q.title,
          if (q.time case final t?) 'time': timeKey(t),
          if (q.days.isNotEmpty) 'days': q.days,
        },
      ),
    );
  }

  void _goal() {
    final title = _text.text.trim();
    _instead(
      (context) => editGoal(
        context,
        widget.planner,
        start: {if (title.isNotEmpty) 'title': title},
      ),
    );
  }

  void _thoughts() {
    final typed = _text.text.trim();
    _instead((context) => planThoughts(context, widget.planner, typed));
  }

  @override
  Widget build(BuildContext context) {
    final fields = _fields;
    final day = parseDay(fields['date']);
    final time = parseTime(fields[_event ? 'start' : 'time']);
    final minutes = fields['minutes'] as int?;
    final end = _event
        ? parseTime(fields['end'])
        : time == null || minutes == null
        ? null
        : time + minutes;
    final repeat = Repeat.fromJson(fields);
    final priority = fields['priority'] as int? ?? 0;
    final list = _store.list(fields['list_id'] as String?);
    return SheetBody(
      title: 'Add',
      buttons: [
        PillButton(
          label: 'Details',
          icon: Icons.tune_rounded,
          style: PillStyle.outline,
          onTap: _more,
        ),
        Expanded(
          child: PillButton(
            label: _event ? 'Add event' : 'Add task',
            icon: Icons.add_rounded,
            enabled: _text.text.trim().isNotEmpty,
            onTap: _add,
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PillTabs(
                value: _event,
                height: 38,
                options: const [(false, 'Task'), (true, 'Event')],
                onPick: (v) => setState(() => _event = v),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    children: [
                      SmallPill(label: 'Habit', emoji: '🌱', onTap: _habit),
                      const SizedBox(width: 6),
                      SmallPill(label: 'Goal', emoji: '🎯', onTap: _goal),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SheetField(
            controller: _text,
            focusNode: _focus,
            hint: _event ? 'Lunch with Sara Friday 1pm' : 'Call Sam tomorrow',
            big: true,
            autofocus: true,
            maxLength: 400,
            onChanged: (_) => setState(() => _added = null),
            onSubmitted: (_) => _add(),
          ),
          if (_added case final text?)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 9, 4, 0),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 17,
                      color: Pastel.of('mint').strong,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        text,
                        style: inter(size: 13.5, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            children: [
              _pill(
                Icons.event_rounded,
                day == null ? 'No date' : dayLabel(day, _store.today),
                day != null,
                (context) async {
                  final d = await pickDay(
                    context,
                    today: _store.today,
                    day: day,
                    canClear: !_event,
                  );
                  if (d != null) {
                    _pick('date', d.day == null ? null : dayKey(d.day!));
                  }
                },
              ),
              _pill(
                Icons.schedule_rounded,
                time == null
                    ? (_event ? 'All day' : 'Time')
                    : end == null
                    ? clock(time)
                    : clockSpan(time, end),
                time != null,
                (context) async {
                  final t = await pickTime(context, time: time);
                  if (t != null) _pick('time', timeKey(t));
                },
              ),
              if (time == null && minutes != null)
                _pill(Icons.hourglass_empty_rounded, length(minutes), true, (
                  context,
                ) async {
                  final m = await pickLength(context, minutes: minutes);
                  if (m != null) _pick('minutes', m == 0 ? null : m);
                }),
              _pill(
                Icons.repeat_rounded,
                repeat.every == Every.none
                    ? 'Repeat'
                    : repeatLabel(repeat.every, days: repeat.days, start: day),
                repeat.every != Every.none,
                (context) async {
                  final e = await pickFrom<Every>(context, [
                    for (final e in Every.values)
                      (e, repeatLabel(e, start: day)),
                  ], current: repeat.every);
                  if (e == null) return;
                  _picked['days'] = null;
                  _pick('repeat', e == Every.none ? null : e.name);
                  if (e != Every.none && day == null) {
                    _pick('date', dayKey(_store.today));
                  }
                },
              ),
              if (!_event) ...[
                _pill(
                  Icons.flag_outlined,
                  priority == 0 ? 'Priority' : priorityNames[priority],
                  priority > 0,
                  (context) async {
                    final p = await pickFrom<int>(context, [
                      for (final (i, name) in priorityNames.indexed) (i, name),
                    ], current: priority);
                    if (p != null) _pick('priority', p == 0 ? null : p);
                  },
                ),
                if (_store.lists.isNotEmpty)
                  _pill(
                    Icons.folder_outlined,
                    list?.name ?? 'List',
                    list != null,
                    (context) async {
                      final id = await pickFrom<String>(context, [
                        ('', 'No list'),
                        for (final l in _store.lists)
                          (l.id, '${l.emoji} ${l.name}'),
                      ], current: list?.id ?? '');
                      if (id == null || !mounted) return;
                      setState(() => _listId = id == '' ? null : id);
                      _pick('list_id', id == '' ? null : id);
                    },
                  ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (widget.planner.ai != null)
            NightCard(
              padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
              onTap: _thoughts,
              child: Row(
                children: [
                  const Emoji('✨', size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'A lot on your mind?',
                          style: inter(
                            size: 14.5,
                            weight: FontWeight.w700,
                            color: NightCard.text,
                          ),
                        ),
                        Text(
                          'Write it all down and Thinklet sorts it',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: inter(size: 12.5, color: NightCard.muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: NightCard.text,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _pick(String field, Object? v) {
    if (mounted) setState(() => _picked[field] = v);
  }

  Widget _pill(
    IconData icon,
    String label,
    bool set,
    void Function(BuildContext context) onTap,
  ) => Builder(
    builder: (context) => Pressable(
      onTap: () => onTap(context),
      label: label,
      radius: 19,
      lift: false,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: set ? TC.accentTint : TC.card,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: set ? Colors.transparent : TC.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: set ? TC.purple : TC.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(
                  size: 13,
                  weight: FontWeight.w600,
                  color: set ? TC.purple : TC.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
