// The sheets where Claude helps to plan. It only suggests: what's ticked is
// added when the user says so.
import 'package:flutter/material.dart';

import '../claude_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'ai.dart';
import 'art.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

/// "Plan with Thinklet": loose thoughts in, tasks, events and habits out. It
/// starts with [typed] when that was typed somewhere else.
Future<void> planThoughts(
  BuildContext context,
  Planner planner, [
  String typed = '',
]) => openSheet(context, builder: (_) => _ThoughtsSheet(planner, typed));

/// "Plan my day": times for the tasks of [day] that have none.
Future<void> planDay(BuildContext context, Planner planner, DateTime day) =>
    openSheet(context, builder: (_) => _DaySheet(planner, day));

/// "Look back with Claude": how the last [n] days went, and what to do next.
Future<void> lookBack(BuildContext context, Planner planner, int n) =>
    openSheet(context, builder: (_) => _ReviewSheet(planner, n));

/// Asking Claude, the wait and what can go wrong, for these sheets.
mixin _Asking<W extends StatefulWidget> on State<W> {
  Planner get planner;
  bool asking = false;
  String? error;

  Future<void> ask(Future<void> Function(PlanAi ai) what) async {
    setState(() {
      asking = true;
      error = null;
    });
    try {
      await what(planner.ai!);
    } on ClaudeException catch (e) {
      error = e.message;
      if (e.authExpired) planner.store.onAuthExpired?.call();
    } finally {
      if (mounted) setState(() => asking = false);
    }
  }

  Widget waiting(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 26),
    child: Column(
      children: [
        const Mascot(size: 120, mood: Mood.calm, prop: Prop.pencil),
        const SizedBox(height: 10),
        Text(text, style: inter(size: 15, weight: FontWeight.w600)),
        const SizedBox(height: 10),
        const Loader(),
      ],
    ),
  );

  Widget problem(String text) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: TC.dangerTint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(text, style: inter(size: 14, height: 1.4, color: TC.danger)),
  );
}

/// A suggestion with a box to tick.
class _Idea extends StatelessWidget {
  const _Idea({
    required this.on,
    required this.onTap,
    required this.emoji,
    required this.color,
    required this.title,
    required this.details,
  });
  final bool on;
  final VoidCallback onTap;
  final String emoji, color, title, details;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: on,
    child: Pressable(
      onTap: onTap,
      label: '$title, $details',
      radius: 18,
      lift: false,
      pressScale: .985,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: on ? 1 : .5,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          decoration: BoxDecoration(
            color: TC.track,
            borderRadius: BorderRadius.circular(18),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                EmojiTile(emoji, color: color, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: inter(
                          size: 15,
                          height: 1.3,
                          weight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        details,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 12.5, height: 1.4, color: TC.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  on ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 24,
                  color: on ? Pastel.of('mint').strong : TC.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ----------------------------------------------------------------- thoughts

class _ThoughtsSheet extends StatefulWidget {
  const _ThoughtsSheet(this.planner, this.typed);
  final Planner planner;
  final String typed;

  @override
  State<_ThoughtsSheet> createState() => _ThoughtsSheetState();
}

class _ThoughtsSheetState extends State<_ThoughtsSheet> with _Asking {
  late final _text = widget.planner.typed('thoughts');
  List<Json>? _items;
  final _off = <int>{}; // unticked

  @override
  Planner get planner => widget.planner;

  @override
  void initState() {
    super.initState();
    if (widget.typed.isEmpty) return;
    _text.text = '${_text.text}\n${widget.typed}'.trim();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _make() => ask((ai) async {
    final items = await ai.fromThoughts(_text.text.trim(), planner.store);
    if (!mounted) return;
    if (items.isEmpty) {
      error = "Thinklet didn't find anything to plan in that.";
    } else {
      _items = items;
      _off.clear();
    }
  });

  void _add() {
    final add = [
      for (final (i, x) in _items!.indexed)
        if (!_off.contains(i))
          {
            ...x,
            if (x['kind'] == 'habit') ...{
              'emoji': lookFor(x['name'] as String)?.emoji ?? '✨',
              'color': lookFor(x['name'] as String)?.color ?? 'mint',
            },
            if (x['kind'] == 'event')
              'color': lookFor(x['title'] as String)?.color ?? 'lilac',
          },
    ];
    planner.store.addAll(add);
    _text.clear();
    Navigator.pop(context);
    planner.store.say?.call('${count(add.length, 'thing')} added');
  }

  String _details(Json x) {
    final today = planner.store.today;
    final day = parseDay(x['date']);
    final time = parseTime(x['time'] ?? x['start']);
    final repeat = Repeat.fromJson(x);
    final steps = (x['subtasks'] as List?)?.length ?? 0;
    return [
      switch (x['kind']) {
        'event' => 'Event',
        'habit' => 'Habit',
        _ => 'Task',
      },
      if (day != null) dayLabel(day, today),
      if (time != null)
        x['minutes'] is int
            ? clockSpan(time, time + (x['minutes'] as int))
            : clock(time)
      else if (x['minutes'] is int)
        length(x['minutes'] as int),
      if (x['kind'] == 'habit')
        repeat.days.isEmpty
            ? 'Every day'
            : repeatLabel(Every.weekly, days: repeat.days)
      else if (repeat.every != Every.none)
        repeatLabel(repeat.every, days: repeat.days, start: day),
      if (x['priority'] case final int p) '${priorityNames[p]} priority',
      if (planner.store.list(x['list_id'] as String?) case final l?) l.name,
      if (x['place'] case final String p) p,
      if (steps > 0) count(steps, 'step'),
    ].join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final ticked = (items?.length ?? 0) - _off.length;
    return SheetBody(
      title: items == null ? 'Plan with Thinklet' : 'Here is your plan',
      buttons: asking
          ? const []
          : items == null
          ? [
              Expanded(
                child: PillButton(
                  label: 'Sort it for me',
                  icon: Icons.auto_awesome_rounded,
                  enabled: _text.text.trim().isNotEmpty,
                  onTap: _make,
                ),
              ),
            ]
          : [
              PillButton(
                label: 'Back',
                style: PillStyle.outline,
                onTap: () => setState(() => _items = null),
              ),
              Expanded(
                child: PillButton(
                  label: 'Add ${count(ticked, 'thing')}',
                  icon: Icons.add_rounded,
                  enabled: ticked > 0,
                  onTap: _add,
                ),
              ),
            ],
      child: asking
          ? waiting('Sorting your thoughts…')
          : items == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Write down everything you have to do, in any order and any '
                  'language. Thinklet turns it into tasks, events and habits for '
                  'you to check.',
                  style: inter(size: 14.5, height: 1.5, color: TC.muted),
                ),
                const SizedBox(height: 14),
                SheetField(
                  controller: _text,
                  hint: 'Pay the rent, dentist on Friday at 4, run 3x a week…',
                  lines: 12,
                  autofocus: true,
                  maxLength: 6000,
                  onChanged: (_) => setState(() {}),
                ),
                if (error case final e?) problem(e),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Untick what you don\'t want. You can change the rest '
                  'afterwards.',
                  style: inter(size: 14, height: 1.45, color: TC.muted),
                ),
                const SizedBox(height: 12),
                for (final (i, x) in items.indexed)
                  () {
                    final title = (x['title'] ?? x['name']) as String;
                    final look = lookFor(title);
                    return _Idea(
                      on: !_off.contains(i),
                      onTap: () => setState(
                        () => _off.contains(i) ? _off.remove(i) : _off.add(i),
                      ),
                      emoji:
                          look?.emoji ??
                          switch (x['kind']) {
                            'event' => '📅',
                            'habit' => '🌱',
                            _ => '📌',
                          },
                      color: look?.color ?? 'lilac',
                      title: title,
                      details: _details(x),
                    );
                  }(),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------- one day

class _DaySheet extends StatefulWidget {
  const _DaySheet(this.planner, this.day);
  final Planner planner;
  final DateTime day;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> with _Asking {
  List<TimeIdea>? _ideas;
  final _off = <TimeIdea>{};
  int _asked = 0; // how many tasks it was about

  @override
  Planner get planner => widget.planner;
  PlannerStore get _store => planner.store;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    // For today, what was missed on other days as well.
    final tasks =
        [
              if (sameDay(widget.day, _store.today)) ..._store.overdue,
              ..._store.tasksOn(widget.day).where((t) => !t.done),
            ]
            .where((t) => t.task.time == null || t.day != widget.day)
            .take(30)
            .toList();
    _asked = tasks.length;
    if (tasks.isEmpty) return;
    await ask((ai) async {
      final ideas = await ai.times(tasks, widget.day, _store);
      _ideas = ideas;
      if (ideas.isEmpty) error = 'There is no room left for more that day.';
    });
  }

  void _use() {
    final use = [..._ideas!.where((x) => !_off.contains(x))];
    for (final x in use) {
      if (x.task.task.repeats) {
        // Only this day gets a time.
        _store.moveTask(x.task, widget.day, time: x.time, keepTime: false);
      } else {
        _store.change(x.task.task.id, {
          'date': dayKey(widget.day),
          'time': timeKey(x.time),
          'minutes': x.minutes,
          'remind': x.task.task.remind ?? 0,
        });
      }
    }
    Navigator.pop(context);
    _store.say?.call('${count(use.length, 'task')} planned');
  }

  @override
  Widget build(BuildContext context) {
    final ideas = _ideas ?? const [];
    final ticked = ideas.length - _off.length;
    return SheetBody(
      title: 'Plan ${midDayLabel(widget.day, _store.today)}',
      buttons: [
        if (!asking && error != null && ideas.isEmpty && _asked > 0)
          Expanded(
            child: PillButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              onTap: _ask,
            ),
          )
        else if (ideas.isNotEmpty)
          Expanded(
            child: PillButton(
              label: 'Use ${count(ticked, 'time')}',
              icon: Icons.check_rounded,
              enabled: ticked > 0,
              onTap: _use,
            ),
          ),
      ],
      child: asking
          ? waiting('Finding good times…')
          : _asked == 0
          ? const EmptyState(
              title: 'Nothing to place',
              text:
                  'Add a few tasks without a time first, and Thinklet finds the '
                  'best moment for each.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error case final e?) problem(e),
                if (ideas.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      ideas.length < _asked
                          ? 'The day is full, so '
                                '${count(_asked - ideas.length, 'task')} '
                                '${_asked - ideas.length == 1 ? 'is' : 'are'} '
                                'left out.'
                          : 'Untick what doesn\'t suit you.',
                      style: inter(size: 14, height: 1.45, color: TC.muted),
                    ),
                  ),
                for (final x in ideas)
                  _Idea(
                    on: !_off.contains(x),
                    onTap: () => setState(
                      () => _off.contains(x) ? _off.remove(x) : _off.add(x),
                    ),
                    emoji: taskLook(x.task.task, _store).emoji,
                    color: taskLook(x.task.task, _store).color,
                    title: x.task.task.title,
                    details:
                        '${clockSpan(x.time, x.time + x.minutes)}  ·  '
                        '${length(x.minutes)}',
                  ),
              ],
            ),
    );
  }
}

// -------------------------------------------------------------- looking back

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet(this.planner, this.n);
  final Planner planner;
  final int n;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> with _Asking {
  Review? _review;
  final _added = <String>{}; // from "next", now tasks

  @override
  Planner get planner => widget.planner;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() => ask((ai) async {
    _review = await ai.review(widget.n, planner.store);
  });

  void _add(String text) {
    planner.store.add<Task>('task', {
      'title': text,
      'date': dayKey(planner.store.today),
    });
    setState(() => _added.add(text));
  }

  @override
  Widget build(BuildContext context) {
    final r = _review;
    return SheetBody(
      title: 'Looking back',
      buttons: [
        if (!asking && error != null)
          Expanded(
            child: PillButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              onTap: _ask,
            ),
          ),
      ],
      child: asking
          ? waiting('Reading your last ${widget.n} days…')
          : r == null
          ? problem(error ?? 'Something went wrong. Please try again.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (r.good.isNotEmpty)
                  _part('What went well', '🎉', 'mint', r.good),
                if (r.hard.isNotEmpty)
                  _part('What got in the way', '🪨', 'peach', r.hard),
                if (r.next.isNotEmpty)
                  _part('Try next', '🌟', 'lilac', r.next, add: true),
              ],
            ),
    );
  }

  Widget _part(
    String title,
    String emoji,
    String color,
    List<String> lines, {
    bool add = false,
  }) {
    final tone = Pastel.of(color);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Emoji(emoji, size: 17),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: grotesk(size: 16, height: 1.3, color: Pastel.ink),
                ),
              ),
            ],
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Row(
                crossAxisAlignment: add
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      line,
                      style: inter(size: 14.5, height: 1.45, color: Pastel.ink),
                    ),
                  ),
                  if (add) ...[
                    const SizedBox(width: 10),
                    DotButton(
                      icon: _added.contains(line)
                          ? Icons.check_rounded
                          : Icons.add_rounded,
                      label: _added.contains(line)
                          ? 'Added to today'
                          : 'Add to today',
                      size: 34,
                      color: _added.contains(line)
                          ? Pastel.ink
                          : const Color(0xB3FFFFFF),
                      iconColor: _added.contains(line)
                          ? NightCard.text
                          : Pastel.ink,
                      onTap: _added.contains(line) ? () {} : () => _add(line),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
