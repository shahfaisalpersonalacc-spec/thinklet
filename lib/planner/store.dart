import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import 'format.dart';
import 'models.dart';

/// A task on one of its days. [day] is null for a task with no date.
class TaskOn {
  TaskOn(this.task, this.day) : done = task.doneOn(day);
  final Task task;
  final DateTime? day;
  final bool done;
}

/// How much of something is done.
typedef Score = ({int done, int of});

extension ScoreShare on Score {
  /// 0 to 1; 0 when there was nothing to do.
  double get share => of == 0 ? 0 : done / of;
  int get percent => (share * 100).round();
}

/// Shows a short message, with a button when [action] is given.
typedef Say =
    void Function(String text, {String? action, VoidCallback? onAction});

/// Takes a change back.
typedef Undo = void Function();

/// The user's planner. A change shows at once and is sent after the ones
/// before it, in order. If the server refuses it, it's taken back and the
/// user is told; without a connection it waits, also after the app was closed.
class PlannerStore extends ChangeNotifier {
  PlannerStore(this._api, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      owner = _api.owner ?? '' {
    _today = dayOf(this.clock());
    _minute = minuteNow;
    _recall();
  }

  final ApiClient _api;
  final DateTime Function() clock;
  final String owner; // whose planner it is

  /// Set by the page that owns the store.
  Say? say;
  VoidCallback? onAuthExpired;

  bool loaded = false;
  String? error; // why the first load failed

  /// The server can't be reached. Changes wait until it can.
  bool get offline => _offline;
  bool _offline = false;

  final _saved = <String, Json>{}; // what the server has
  final _items = <String, PlanItem>{}; // that, with the waiting changes on top
  final _waiting = <_Change>[];
  bool _sending = false;
  bool _gone = false;
  Timer? _retry;
  int _pause = 0; // seconds before it's tried again

  @override
  void dispose() {
    _gone = true;
    _retry?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------ today

  late DateTime _today;
  DateTime get today => _today;
  late int _minute;

  /// Minutes since midnight.
  int get minuteNow => clock().hour * 60 + clock().minute;

  /// Called now and then, so the pages move on with the clock.
  void tick() {
    if (minuteNow == _minute && sameDay(_today, clock())) return;
    _minute = minuteNow;
    _today = dayOf(clock());
    _changed();
  }

  // ---------------------------------------------------------------- changing

  /// Loads everything (again). It waits for changes already on their way, so
  /// an older answer can't overwrite them.
  Future<void> load() {
    if (!loaded) error = null; // trying again
    for (final c in _waiting.skip(_sending ? 1 : 0)) {
      if (c.reload) return c.done.future; // one is waiting already
    }
    return _push(_Change());
  }

  /// Adds an item of [kind] and returns it.
  T add<T extends PlanItem>(String kind, Json fields) =>
      addAll([
            {...fields, 'kind': kind},
          ]).single
          as T;

  /// Adds several items, each with its `kind`.
  List<PlanItem> addAll(List<Json> items) {
    final all = [
      for (final x in items)
        mergeItem({'id': x['id'] ?? newId()}, x)
          ..remove('created_at')
          ..remove('updated_at'),
    ];
    for (var i = 0; i < all.length; i += 50) {
      _push(
        _Change(
          add: {
            for (final x in all.sublist(i, math.min(i + 50, all.length)))
              x['id']: x,
          },
        ),
      );
    }
    return [for (final x in all) _items[x['id']]!];
  }

  /// Changes some fields of an item; null removes one.
  void change(String id, Json patch) => _push(_Change(edit: {id: patch}));

  /// Deletes an item and offers Undo.
  void remove(PlanItem item, String message) {
    final json = _now(item).json;
    _push(_Change(remove: {item.id}));
    say?.call(message, action: 'Undo', onAction: () => addAll([json]));
  }

  /// [item] as it is now; it may have been changed since it was shown.
  PlanItem _now(PlanItem item) => _items[item.id] ?? item;

  Future<void> _push(_Change c) {
    _waiting.add(c);
    _apply(c);
    if (!_sending) _sendAll();
    return c.done.future;
  }

  Future<void> _sendAll() async {
    _retry?.cancel();
    _sending = true;
    while (_waiting.isNotEmpty && !_gone) {
      final c = _waiting.first;
      try {
        // A connection can be so bad that no answer ever comes.
        await (c.reload
            ? _fetch().timeout(const Duration(minutes: 1))
            : _send(c).timeout(const Duration(seconds: 20)));
        _pause = 0;
        if (_offline) _nowOnline();
      } on AuthExpired {
        if (_gone) break;
        _dropReloads();
        _keep(); // for after signing in again
        onAuthExpired?.call();
        break;
      } on Offline catch (e) {
        if (!_gone) _nowOffline(e.message);
        break;
      } on TimeoutException {
        if (!_gone) _nowOffline(Offline().message);
        break;
      } on ApiException catch (e) {
        if (_gone) break;
        if (c.reload) {
          if (!loaded) error = e.message;
        } else if ((e.status ?? 500) >= 500 && ++c.tries < 3) {
          _tryLater(); // the server has a bad moment
          break;
        } else {
          say?.call(e.message, action: 'Try again', onAction: () => _push(c));
        }
      }
      _waiting.remove(c);
      if (_gone) break;
      _apply(c);
      if (!c.done.isCompleted) c.done.complete();
    }
    _sending = false;
    // Also what's saved in an editor that was still open after signing out.
    if (_gone || _waiting.isEmpty) _keep();
  }

  Future<void> _fetch() async {
    final items = await _api.plannerItems();
    _saved
      ..clear()
      ..addEntries([for (final x in items) MapEntry(x['id'], x)]);
    loaded = true;
    error = null;
  }

  /// Sending it twice is the same as once, so after a lost answer it's simply
  /// sent again.
  Future<void> _send(_Change c) async {
    if (c.add.isNotEmpty) {
      for (final x in await _api.addPlannerItems([...c.add.values])) {
        _saved[x['id']] = x;
      }
    }
    Future<void> unlessGone(String id, Future<void> Function() send) async {
      try {
        await send();
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
        _saved.remove(id); // deleted on another device meanwhile
      }
    }

    for (final MapEntry(key: id, value: patch) in c.edit.entries) {
      await unlessGone(id, () async {
        _saved[id] = await _api.updatePlannerItem(id, patch);
      });
    }
    for (final id in c.remove) {
      await unlessGone(id, () async {
        await _api.deletePlannerItem(id);
        _saved.remove(id);
      });
    }
  }

  // ------------------------------------------------------ without a connection

  void _nowOffline(String message) {
    _offline = true;
    if (!loaded) error = message;
    _dropReloads(); // there's one as soon as it works again
    _tryLater();
    _changed();
  }

  /// Nobody should be kept waiting for them.
  void _dropReloads() => _waiting.removeWhere((c) {
    if (c.reload && !c.done.isCompleted) c.done.complete();
    return c.reload;
  });

  /// What's waiting stays, and is sent again in a while.
  void _tryLater() {
    _keep();
    _pause = (_pause * 2).clamp(4, 16);
    _retry = Timer(
      Duration(seconds: _pause),
      () => _waiting.isEmpty ? _push(_Change()) : _sendAll(),
    );
  }

  void _nowOnline() {
    _offline = false;
    // Other devices may have changed things meanwhile.
    if (!_waiting.any((c) => c.reload)) _waiting.add(_Change());
  }

  String get _key => 'thinklet.unsent $owner';
  bool _kept = false; // whether there's a copy on the device

  /// Keeps a copy of what's waiting, so that closing the app doesn't lose it.
  Future<void> _keep() async {
    final left = [..._waiting.where((c) => !c.reload)];
    if (left.isEmpty && !_kept) return;
    _kept = left.isNotEmpty;
    try {
      final p = await SharedPreferences.getInstance();
      await (left.isEmpty
          ? p.remove(_key)
          : p.setString(_key, jsonEncode(left)));
    } catch (_) {
      // No storage (a private window): then only while the app is open.
    }
  }

  /// Sends what was left from the last time.
  Future<void> _recall() async {
    try {
      final p = await SharedPreferences.getInstance();
      final left = jsonDecode(p.getString(_key) ?? '[]') as List;
      if (_gone || left.isEmpty) return;
      _kept = true;
      for (final c in left) {
        _push(_Change.fromJson(c as Json));
      }
    } catch (_) {
      // No storage.
    }
  }

  /// Works out again what the items touched by [c] look like.
  void _apply(_Change c) {
    for (final id in c.reload ? {..._saved.keys, ..._items.keys} : c.ids) {
      Json? now = _saved[id];
      for (final w in _waiting) {
        now = w.apply(id, now);
      }
      final item = now == null ? null : PlanItem.parse(now);
      if (item == null) {
        _items.remove(id);
      } else {
        _items[id] = item;
      }
    }
    _changed();
  }

  void _changed() {
    if (_gone) return;
    _sorted.clear();
    _byDay = null;
    notifyListeners();
  }

  // ----------------------------------------------------------------- reading

  final _sorted = <Type, List<PlanItem>>{};

  List<T> _all<T extends PlanItem>() =>
      (_sorted[T] ??= _items.values.whereType<T>().toList()) as List<T>;

  List<Task> get tasks => _all();
  List<Event> get events => _all();
  List<Goal> get goals => _all();
  List<PlanList> get lists => _all();
  List<FocusSession> get sessions => _all();
  List<Habit> get allHabits => _all();
  List<Habit> get habits => [...allHabits.where((h) => !h.archived)];

  PlanItem? item(String? id) => _items[id];
  Task? task(String? id) => switch (_items[id]) {
    final Task t => t,
    _ => null,
  };
  PlanList? list(String? id) => switch (_items[id]) {
    final PlanList l => l,
    _ => null,
  };
  Goal? goal(String? id) => switch (_items[id]) {
    final Goal g => g,
    _ => null,
  };

  bool get isEmpty => _items.isEmpty;

  /// Single tasks by day, plus the repeating ones, which need checking.
  ({Map<String, List<Task>> days, List<Task> repeating})? _byDay;
  ({Map<String, List<Task>> days, List<Task> repeating}) get _index {
    if (_byDay case final i?) return i;
    final days = <String, List<Task>>{};
    final repeating = <Task>[];
    for (final t in tasks) {
      if (t.repeats) {
        repeating.add(t);
      } else if (t.date != null) {
        (days[dayKey(t.date!)] ??= []).add(t);
      }
    }
    return _byDay = (days: days, repeating: repeating);
  }

  /// The tasks for [day]: by time, then the most important first.
  List<TaskOn> tasksOn(DateTime day) => [
    for (final t in _index.days[dayKey(day)] ?? const <Task>[]) TaskOn(t, day),
    for (final t in _index.repeating)
      if (t.isOn(day)) TaskOn(t, day),
  ]..sort(_order);

  static int _order(TaskOn a, TaskOn b) {
    final time = (a.task.time ?? 1440).compareTo(b.task.time ?? 1440);
    if (time != 0) return time;
    final important = b.task.priority.compareTo(a.task.priority);
    if (important != 0) return important;
    return (a.task.createdAt ?? _later).compareTo(b.task.createdAt ?? _later);
  }

  static final _later = DateTime(9999);

  /// Every open task once, with the day it's for: a repeating one on its
  /// missed day, or else its next day. Overdue first, no date last.
  List<TaskOn> get open {
    final out = <TaskOn>[];
    for (final t in tasks) {
      if (!t.repeats) {
        if (!t.doneOn(null)) out.add(TaskOn(t, t.date));
      } else if (_nextFor(t) case final day?) {
        out.add(TaskOn(t, day));
      }
    }
    return out..sort((a, b) {
      final day = (a.day ?? _later).compareTo(b.day ?? _later);
      return day != 0 ? day : _order(a, b);
    });
  }

  DateTime? _nextFor(Task t) {
    // Only the latest day counts as missed, unless it was done or taken out.
    final latest = t.repeat.last(t.date!, today);
    if (latest != null && t.isOn(latest) && !t.doneOn(latest)) return latest;
    var day = t.repeat.next(t.date!, addDays(today, 1));
    while (day != null && t.doneOn(day)) {
      day = t.repeat.next(t.date!, addDays(day, 1));
    }
    return day;
  }

  /// Open tasks whose day has passed.
  List<TaskOn> get overdue => [
    ...open.where((t) => t.day != null && t.day!.isBefore(today)),
  ];

  /// Finished tasks, newest first: single ones by when, repeating ones by
  /// each day they were done.
  List<TaskOn> doneSince(DateTime from) =>
      [
          for (final t in tasks)
            if (t.repeats)
              for (final key in t.log.keys) TaskOn(t, parseDay(key))
            else if (t.doneAt != null)
              TaskOn(t, t.date),
        ].where((t) => !doneDay(t).isBefore(from)).toList()
        ..sort((a, b) => doneDay(b).compareTo(doneDay(a)));

  /// When [t] was finished.
  DateTime doneDay(TaskOn t) =>
      t.task.repeats ? t.day! : t.task.doneAt ?? _later;

  List<Event> eventsOn(DateTime day) => [...events.where((e) => e.isOn(day))]
    ..sort(
      (a, b) =>
          (a.hoursOn(day)?.start ?? -1).compareTo(b.hoursOn(day)?.start ?? -1),
    );

  /// The colours of what's planned on [day], for the dots in a calendar. What
  /// comes every day is left out.
  List<String> marksOn(DateTime day) => {
    for (final e in eventsOn(day))
      if (!e.repeat.often) e.color,
    for (final t in _index.days[dayKey(day)] ?? const <Task>[])
      if (!t.doneOn(day)) list(t.listId)?.color ?? 'lilac',
  }.take(3).toList();

  List<Habit> habitsOn(DateTime day) => [...habits.where((h) => h.isOn(day))];

  /// Tasks and habits of [day] together. A habit counts from the day it was
  /// made on, and not ahead of time.
  Score scoreOn(DateTime day) {
    final tasks = tasksOn(day);
    final habits = [
      if (!day.isAfter(today))
        ...habitsOn(day).where((h) => !day.isBefore(h.since(today))),
    ];
    return (
      done:
          tasks.where((t) => t.done).length +
          habits.where((h) => h.doneOn(day)).length,
      of: tasks.length + habits.length,
    );
  }

  /// Days in a row on which something was done, up to [today]. Today only
  /// counts once there is.
  int get streak {
    final days = {
      for (final t in tasks)
        if (t.repeats)
          ...t.log.keys
        else if (t.doneAt case final at?)
          dayKey(at),
      for (final h in allHabits)
        for (final MapEntry(key: day, value: n) in h.log.entries)
          if (n >= h.target) day,
    };
    var n = 0;
    for (
      var d = days.contains(dayKey(today)) ? today : addDays(today, -1);
      days.contains(dayKey(d));
      d = addDays(d, -1)
    ) {
      n++;
    }
    return n;
  }

  int focusOn(DateTime day) => sessions
      .where((s) => sameDay(s.day, day))
      .fold(0, (sum, s) => sum + s.minutes);

  List<Task> tasksOfGoal(Goal g) => [...tasks.where((t) => t.goalId == g.id)];

  /// A goal's own steps and the tasks linked to it.
  Score goalScore(Goal g) {
    if (g.doneAt != null) return (done: 1, of: 1);
    final linked = tasksOfGoal(g);
    return (
      done:
          g.steps.where((s) => s.done).length +
          linked.where((t) => t.doneOn(today)).length,
      of: g.steps.length + linked.length,
    );
  }

  /// Everything whose text contains [words], best matches first.
  List<PlanItem> search(String words) {
    final q = words.trim().toLowerCase();
    if (q.isEmpty) return const [];
    int? rank(PlanItem x) {
      final (title, more) = switch (x) {
        Task() => (x.title, '${x.notes} ${x.tags.join(' ')}'),
        Event() => (x.title, '${x.notes} ${x.place}'),
        Habit() => (x.name, ''),
        Goal() => (x.title, x.notes),
        PlanList() => (x.name, ''),
        FocusSession() => ('', ''),
      };
      final at = title.toLowerCase().indexOf(q);
      if (at == 0) return 0;
      if (at > 0) return 1;
      return more.toLowerCase().contains(q) ? 2 : null;
    }

    final found = [
      for (final x in _items.values)
        if (rank(x) case final r?) (r, x),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, x) in found) x];
  }

  // ----------------------------------------------------------------- actions

  /// Ticks or unticks [t].
  void toggle(TaskOn t) {
    if (t.task.repeats) {
      change(t.task.id, {
        'log': {dayKey(t.day ?? today): t.done ? 0 : 1},
        'doing': null,
      });
    } else {
      change(t.task.id, {
        'done_at': t.done ? null : clock().toUtc().toIso8601String(),
        'doing': null,
      });
    }
  }

  /// Moves [t] to [day] (null: no date). Only this day of a repeating task
  /// moves: it becomes a task of its own.
  Undo moveTask(
    TaskOn t,
    DateTime? day, {
    int? time,
    bool keepTime = true,
  }) => _plan(t.task, {
    'date': day == null ? null : dayKey(day),
    if (!keepTime || day == null)
      'time': time == null || day == null ? null : timeKey(time),
    if (day == null) 'remind': null,
    // Ticked already: so is the one that moves.
    if (t.task.repeats && t.done) 'done_at': clock().toUtc().toIso8601String(),
  }, only: t.task.repeats ? t.day : null);

  /// Moves late tasks to today, and offers one Undo for all of them.
  void moveToToday(List<TaskOn> late) {
    final back = [for (final t in late) moveTask(t, today)];
    say?.call(
      '${count(late.length, 'task')} moved to today',
      action: 'Undo',
      onAction: () {
        for (final undo in back.reversed) {
          undo();
        }
      },
    );
  }

  /// Moves [e], from the time it began on [began], to begin on [day]: at
  /// [start] if given, or without its hours ([allDay]). Only this one of a
  /// repeating event moves: it becomes an event of its own.
  Undo moveEvent(
    Event e,
    DateTime began,
    DateTime day, {
    int? start,
    bool allDay = false,
  }) {
    final at = allDay ? null : start ?? e.start;
    // Without its hours, a night is one day.
    final more = e.start != null && e.minutes < 1440 ? 0 : e.moreDays;
    return _plan(e, {
      'date': dayKey(day),
      'end_date': at == null && more > 0 ? dayKey(addDays(day, more)) : null,
      'start': null,
      'end': null,
      if (at != null) ...eventHours(day, at, e.minutes),
    }, only: e.repeats ? began : null);
  }

  /// Gives [item] other fields. [only]: one day of something that repeats,
  /// which becomes an item of its own.
  Undo _plan(PlanItem item, Json fields, {DateTime? only}) {
    final json = _now(item).json;
    if (only == null) {
      final was = {for (final k in fields.keys) k: json[k]};
      change(item.id, fields);
      return () => change(item.id, was);
    }
    final id = newId();
    final copy = mergeItem(json, {
      'id': id,
      for (final k in const [
        'repeat', 'days', 'until', 'skip', 'log', 'done_at', 'doing', //
        'created_at', 'updated_at',
      ])
        k: null,
      ...fields,
    });
    // In one: the day must not go without the copy being there.
    _push(_Change(add: {id: copy}, edit: {item.id: _skip(item.id, only)}));
    return () => _push(
      _Change(edit: {item.id: _skip(item.id, only, back: true)}, remove: {id}),
    );
  }

  /// Takes one day out of a repeating task or event, and offers Undo.
  void skipDay(PlanItem item, DateTime day, String message) {
    change(item.id, _skip(item.id, day));
    say?.call(
      message,
      action: 'Undo',
      onAction: () => change(item.id, _skip(item.id, day, back: true)),
    );
  }

  /// The days taken out of something that repeats, with [day] or without it.
  Json _skip(String id, DateTime day, {bool back = false}) {
    final key = dayKey(day);
    final days = [
      for (final d in _items[id]?.json['skip'] as List? ?? const [])
        if (d != key) d,
      if (!back) key,
    ];
    return {'skip': days.isEmpty ? null : days};
  }

  void setHabit(Habit h, DateTime day, int count) => change(h.id, {
    'log': {dayKey(day): math.max(0, count)},
  });
}

/// A change on its way to the server: new items, other fields for some, and
/// some to delete. With none of these it's a reload of everything.
class _Change {
  _Change({this.add = const {}, this.edit = const {}, this.remove = const {}});

  _Change.fromJson(Json j)
    : add = (j['add'] as Json).cast(),
      edit = (j['edit'] as Json).cast(),
      remove = {...(j['remove'] as List).cast()};

  final Map<String, Json> add, edit; // by id
  final Set<String> remove;
  final done = Completer<void>();
  int tries = 0; // that the server failed at

  bool get reload => add.isEmpty && edit.isEmpty && remove.isEmpty;
  Set<String> get ids => {...add.keys, ...edit.keys, ...remove};

  /// The item [id] after this change; [base] is the one before it.
  Json? apply(String id, Json? base) {
    if (remove.contains(id)) return null;
    final now = base ?? add[id];
    final fields = edit[id];
    return now == null || fields == null ? now : mergeItem(now, fields);
  }

  Json toJson() => {
    'add': add,
    'edit': edit,
    'remove': [...remove],
  };
}

final _random = math.Random.secure();

/// A random id (UUID v4). The app makes them, so a new item can be shown,
/// and changed, before the server has answered.
String newId() {
  final b = List.generate(16, (_) => _random.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
