// What the editors share: the fields being changed, and the rows for them.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../claude_service.dart';
import '../phone_text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'store.dart';
import 'ui.dart';

/// An item's fields while they're edited.
class Draft {
  Draft(this._was, {Json start = const {}, this.needs = 'title'})
    : now = {..._was, ...start};
  final Json _was;
  final Json now;
  final String needs; // the field it can't be without

  /// The item is going or gone: there's nothing to save.
  bool dropped = false;

  /// Sets a field. Empty text, an empty list and null all take it away.
  void set(String name, Object? v) {
    if (v == null || v == '' || v is List && v.isEmpty) {
      now.remove(name);
    } else {
      now[name] = v;
    }
  }

  /// What's different from before, for the store. A name that was emptied by
  /// mistake stays what it was.
  Json get changes => {
    for (final k in {..._was.keys, ...now.keys})
      if (jsonEncode(_was[k]) != jsonEncode(now[k]) &&
          (k != needs || now[k] != null))
        k: k == 'log' ? _ticked : now[k],
  };

  /// Only the days that changed: others may be ticked on another device.
  Json get _ticked {
    final was = _was['log'] as Map? ?? const {};
    return {
      for (final MapEntry(:key, :value) in (now['log'] as Map).entries)
        if (value != was[key]) '$key': value,
    };
  }
}

/// Opens [builder]'s editor for [item] (null: a new one of [kind]). What's
/// changed on an existing item is saved when it closes; a new one is only
/// added by its button, which pops with true.
Future<T?> openEditor<T extends PlanItem>(
  BuildContext context,
  PlannerStore store, {
  required String kind,
  required T? item,
  required Widget Function(Draft draft) builder,
  Json start = const {},
  String needs = 'title',
}) async {
  final draft = Draft(item?.json ?? const {}, start: start, needs: needs);
  final add = await openSheet<bool>(context, builder: (_) => builder(draft));
  if (draft.dropped) return null;
  if (item == null) {
    if (draft.now[needs] == null) return null;
    if (add == true) return store.add<T>(kind, draft.now);
    // A tap beside the sheet closes it too, perhaps by mistake.
    store.say?.call(
      '${kind[0].toUpperCase()}${kind.substring(1)} not added',
      action: 'Add it',
      onAction: () => store.add<T>(kind, draft.now),
    );
    return null;
  }
  final changes = draft.changes;
  if (changes.isEmpty) return item;
  if (store.item(item.id) == null) {
    store.say?.call(
      'It was deleted on another device',
      action: 'Keep it',
      onAction: () => store.addAll([mergeItem(item.json, changes)]),
    );
    return null;
  }
  store.change(item.id, changes);
  return item;
}

/// The start of every editor's state: text boxes that write to the draft.
abstract class EditorState<W extends StatefulWidget> extends State<W> {
  Draft get draft;
  Planner get planner;
  PlannerStore get store => planner.store;
  Json get now => draft.now;

  final _boxes = <String, TextEditingController>{};

  /// The text box for [field].
  TextEditingController box(String field) => _boxes[field] ??= () {
    final c = TextEditingController(text: now[field] as String? ?? '');
    c.addListener(() {
      final was = now[field];
      draft.set(field, c.text.trim());
      // The button waits for a title.
      if ((was == null) != (now[field] == null) && mounted) setState(() {});
    });
    return c;
  }();

  void set(String field, Object? v) => setState(() => draft.set(field, v));

  /// The box for the item's name. Enter does what the button at the bottom
  /// does. On a phone the keyboard's tick only closes the keyboard: there may
  /// be more to fill in.
  Widget nameBox(
    String field,
    String hint, {
    required bool autofocus,
    int lines = 1,
    int maxLength = 300,
  }) => SheetField(
    controller: box(field),
    hint: hint,
    big: true,
    lines: lines,
    maxLength: maxLength,
    autofocus: autofocus,
    onSubmitted: isTouch
        ? null
        : (_) {
            if (now[field] != null) Navigator.pop(context, true);
          },
  );

  @override
  void dispose() {
    for (final c in _boxes.values) {
      c.dispose();
    }
    super.dispose();
  }

  // --------------------------------------------------------------- the rows

  DateTime? day(String field) => parseDay(now[field]);
  int? time(String field) => parseTime(now[field]);
  Repeat get repeat => Repeat.fromJson(now);
  bool get repeats => repeat.every != Every.none;

  /// Which of its days it was opened from, for something that repeats.
  DateTime? get openedOn => null;

  /// Puts it on another day.
  void moveTo(DateTime to) => now['date'] = dayKey(to);

  Widget dayRow(
    String field,
    String label, {
    IconData icon = Icons.event_rounded,
    bool canClear = true,
    String none = 'No date',
    VoidCallback? after,
  }) {
    final d = day(field);
    return DetailRow(
      icon: icon,
      label: label,
      value: d == null ? none : dayLabel(d, store.today),
      set: d != null,
      onTap: (context) async {
        final picked = await pickDay(
          context,
          today: store.today,
          day: d,
          canClear: canClear,
        );
        if (picked == null || !mounted) return;
        set(field, picked.day == null ? null : dayKey(picked.day!));
        after?.call();
      },
      onClear: canClear
          ? () {
              set(field, null);
              after?.call();
            }
          : null,
    );
  }

  Widget timeRow(
    String field,
    String label, {
    bool canClear = true,
    void Function(int? time)? after,
  }) {
    final t = time(field);
    return DetailRow(
      icon: Icons.schedule_rounded,
      label: label,
      value: t == null ? 'No time' : clock(t),
      set: t != null,
      onTap: (context) async {
        final picked = await pickTime(context, time: t);
        if (picked == null || !mounted) return;
        set(field, timeKey(picked));
        after?.call(picked);
      },
      onClear: canClear
          ? () {
              set(field, null);
              after?.call(null);
            }
          : null,
    );
  }

  static const _reminders = [0, 5, 10, 15, 30, 60, 120, 1440];

  Widget remindRow() {
    final m = now['remind'] as int?;
    return DetailRow(
      icon: Icons.notifications_none_rounded,
      label: 'Remind me',
      value: remindLabel(m),
      set: m != null,
      onTap: (context) async {
        final picked = await pickFrom<int>(context, [
          (-1, remindLabel(null)),
          for (final x in _reminders) (x, remindLabel(x)),
        ], current: m ?? -1);
        if (picked != null && mounted) {
          set('remind', picked < 0 ? null : picked);
        }
      },
    );
  }

  void setRepeat(Every to) => setState(() {
    final did = repeats, on = openedOn ?? day('date') ?? store.today;
    draft.set('repeat', to == Every.none ? null : to.name);
    if (to != Every.weekly) draft.set('days', null);
    if (repeats) {
      now['date'] ??= dayKey(on); // it needs a day to begin on
    } else {
      draft
        ..set('until', null)
        ..set('skip', null);
      // The one that's left is the one it was opened from.
      if (did) moveTo(on);
    }
  });

  /// How often it comes back, on which days, and until when.
  List<Widget> repeatRows() {
    final r = repeat, start = day('date');
    return [
      DetailRow(
        icon: Icons.repeat_rounded,
        label: 'Repeat',
        value: repeatLabel(r.every, days: r.days, start: start),
        set: r.every != Every.none,
        onTap: (context) async {
          final picked = await pickFrom<Every>(context, [
            for (final e in Every.values) (e, repeatLabel(e, start: start)),
          ], current: r.every);
          if (picked != null && mounted) setRepeat(picked);
        },
      ),
      if (r.every == Every.weekly)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: WeekdayRow(
            days: r.days.isEmpty && start != null ? [start.weekday] : r.days,
            onChanged: (days) => set('days', days),
          ),
        ),
      if (r.every != Every.none)
        dayRow('until', 'Ends', icon: Icons.event_busy_rounded, none: 'Never'),
    ];
  }
}

/// A label above a group of an editor's fields.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 0, 7),
    child: Row(
      children: [
        Expanded(child: Text(text, style: capsLabel())),
        ?action,
      ],
    ),
  );
}

/// The steps of a task or a goal: tick, change, add and take them away. With
/// Claude, "Break it into steps" suggests some.
class StepsEditor extends StatefulWidget {
  const StepsEditor({
    super.key,
    required this.planner,
    required this.steps,
    required this.onChanged,
    required this.title,
    this.goal = false,
  });
  final Planner planner;
  final List<PlanStep> steps;
  final ValueChanged<List<PlanStep>> onChanged;
  final String Function() title; // what the steps are for
  final bool goal;

  @override
  State<StepsEditor> createState() => _StepsEditorState();
}

class _StepsEditorState extends State<StepsEditor> {
  late final _rows = [
    for (final s in widget.steps)
      (text: TextEditingController(text: s.text), done: s.done),
  ];
  late final _new = TextEditingController()..addListener(_tell);
  final _newFocus = FocusNode();
  bool _asking = false;
  String? _error;

  @override
  void dispose() {
    for (final r in _rows) {
      r.text.dispose();
    }
    _new.dispose();
    _newFocus.dispose();
    super.dispose();
  }

  void _tell() => widget.onChanged([
    for (final r in _rows)
      if (r.text.text.trim().isNotEmpty)
        PlanStep(r.text.text.trim(), done: r.done),
    // Typed, and saved without Enter.
    if (_new.text.trim().isNotEmpty && _rows.length < 50)
      PlanStep(_new.text.trim()),
  ]);

  void _add(Iterable<String> steps) {
    setState(() {
      for (final s in steps) {
        if (s.trim().isNotEmpty && _rows.length < 50) {
          _rows.add((text: TextEditingController(text: s.trim()), done: false));
        }
      }
    });
    _tell();
  }

  void _addTyped() {
    _add([_new.text]);
    _new.clear();
    _newFocus.requestFocus(); // on to the next one
  }

  void _remove(int i) {
    final gone = _rows[i].text;
    setState(() => _rows.removeAt(i));
    _tell();
    // Its text box is still on screen until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
  }

  Future<void> _ask() async {
    final title = widget.title().trim();
    if (title.isEmpty) {
      return setState(() => _error = 'Give it a name first.');
    }
    setState(() {
      _asking = true;
      _error = null;
    });
    try {
      final steps = await widget.planner.ai!.steps(
        title,
        already: [for (final r in _rows) r.text.text],
        goal: widget.goal,
      );
      if (mounted) _add(steps);
    } on ClaudeException catch (e) {
      if (mounted) setState(() => _error = e.message);
      if (e.authExpired) widget.planner.store.onAuthExpired?.call();
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(
        'Steps',
        action: widget.planner.ai == null
            ? null
            : _asking
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Loader(),
              )
            : TextLink('Break it into steps ✨', onTap: _ask),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: TC.track,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            for (final (i, r) in _rows.indexed)
              Row(
                key: ObjectKey(r.text),
                children: [
                  TickBox(
                    done: r.done,
                    size: 20,
                    label: r.text.text,
                    onTap: () {
                      setState(() => _rows[i] = (text: r.text, done: !r.done));
                      _tell();
                    },
                  ),
                  Expanded(
                    child: TextField(
                      contextMenuBuilder: textMenu,
                      controller: r.text,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 300,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => _tell(),
                      style:
                          inter(
                            size: 14.5,
                            height: 1.35,
                            color: r.done ? TC.muted : TC.ink,
                          ).copyWith(
                            decoration: r.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                      decoration: _plain(''),
                    ),
                  ),
                  DotButton(
                    icon: Icons.close_rounded,
                    label: 'Remove step',
                    size: 30,
                    color: Colors.transparent,
                    iconColor: TC.muted,
                    onTap: () => _remove(i),
                  ),
                ],
              ),
            Row(
              children: [
                SizedBox(
                  width: 34,
                  height: 38,
                  child: Icon(Icons.add_rounded, size: 20, color: TC.muted),
                ),
                Expanded(
                  child: TextField(
                    contextMenuBuilder: textMenu,
                    controller: _new,
                    focusNode: _newFocus,
                    maxLength: 300,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addTyped(),
                    style: inter(size: 14.5, height: 1.35),
                    decoration: _plain('Add a step'),
                  ),
                ),
                ListenableBuilder(
                  listenable: _new,
                  builder: (_, _) => _new.text.trim().isEmpty
                      ? const SizedBox()
                      : TextLink('Add', onTap: _addTyped),
                ),
              ],
            ),
          ],
        ),
      ),
      if (_error case final e?)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(e, style: inter(size: 13, color: TC.danger)),
        ),
    ],
  );

  static InputDecoration _plain(String hint) => InputDecoration(
    isDense: true,
    counterText: '',
    hintText: hint,
    hintStyle: inter(size: 14.5, color: TC.muted),
    border: InputBorder.none,
    contentPadding: const EdgeInsets.symmetric(vertical: 9),
  );
}
