// What the planner holds (tasks, events, habits, goals, lists and focus
// sessions), read from the JSON the server keeps.
//
// A day is a DateTime at local midnight; a time is minutes after midnight.
import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

// ------------------------------------------------------------ days and times

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// [n] days after [day], by the calendar (so clock changes don't matter).
DateTime addDays(DateTime day, int n) =>
    DateTime(day.year, day.month, day.day + n);

int daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The Monday of [day]'s week.
DateTime weekStart(DateTime day) => addDays(day, 1 - day.weekday);

int daysInMonth(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

String _two(int n) => n.toString().padLeft(2, '0');

/// "2027-01-02", how a day is saved.
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

DateTime? parseDay(Object? v) => v is String ? dayOf(DateTime.parse(v)) : null;

/// "17:30", how a time is saved.
String timeKey(int minutes) => '${_two(minutes ~/ 60)}:${_two(minutes % 60)}';

int? parseTime(Object? v) => v is String
    ? int.parse(v.substring(0, 2)) * 60 + int.parse(v.substring(3, 5))
    : null;

/// The fields of an event that starts [start] minutes into [day] and takes
/// [minutes].
Json eventHours(DateTime day, int start, int minutes) {
  final end = start + minutes;
  return {
    'start': timeKey(start),
    'end': timeKey(end % 1440),
    if (end >= 1440) 'end_date': dayKey(addDays(day, end ~/ 1440)),
  };
}

// ------------------------------------------------------------------- repeats

/// How often something comes back. The names are what the server stores.
enum Every { none, daily, weekdays, weekly, monthly, yearly }

class Repeat {
  Repeat.fromJson(Json j)
    : every = Every.values.asNameMap()[j['repeat']] ?? Every.none,
      days = [for (final d in j['days'] as List? ?? const []) d as int],
      until = parseDay(j['until']),
      skip = {for (final d in j['skip'] as List? ?? const []) d as String};

  final Every every;
  final List<int> days; // weekly: which ones, Monday = 1
  final DateTime? until; // the last day it can fall on
  final Set<String> skip; // single days taken out

  /// Every day, or nearly.
  bool get often => every == Every.daily || every == Every.weekdays;

  /// Whether something that began on [start] also falls on [day].
  bool fallsOn(DateTime start, DateTime day) =>
      _planned(start, day) &&
      (every == Every.none || !skip.contains(dayKey(day)));

  /// The same, for the days taken out as well.
  bool _planned(DateTime start, DateTime day) {
    if (daysBetween(start, day) < 0) return false;
    if (every == Every.none) return sameDay(start, day);
    if (until != null && daysBetween(until!, day) > 0) return false;
    return switch (every) {
      Every.none || Every.daily => true,
      Every.weekdays => day.weekday <= DateTime.friday,
      Every.weekly =>
        days.isEmpty
            ? day.weekday == start.weekday
            : days.contains(day.weekday),
      // The 31st falls on the last day of a shorter month.
      Every.monthly => day.day == math.min(start.day, daysInMonth(day)),
      Every.yearly =>
        day.month == start.month &&
            day.day == math.min(start.day, daysInMonth(day)),
    };
  }

  /// The first day from [from] on that it falls on, looking a year ahead.
  DateTime? next(DateTime start, DateTime from) {
    var day = daysBetween(start, from) > 0 ? from : start;
    for (var i = 0; i < 400; i++, day = addDays(day, 1)) {
      if (fallsOn(start, day)) return day;
    }
    return null;
  }

  /// The latest day up to [day] that it was planned for, looking a year back.
  /// It may have been taken out since.
  DateTime? last(DateTime start, DateTime day) {
    for (var i = 0; i < 400 && daysBetween(start, day) >= 0; i++) {
      if (_planned(start, day)) return day;
      day = addDays(day, -1);
    }
    return null;
  }
}

// --------------------------------------------------------------------- items

/// [base] with [patch] on top, merged the way the server does it: null
/// removes a field, and `log` is merged day by day.
Json mergeItem(Json base, Json patch) {
  final out = {...base, ...patch};
  if (patch['log'] case final Map log) {
    out['log'] = {...?base['log'] as Map?, ...log};
  }
  return out..removeWhere((_, v) => v == null);
}

Map<String, int> _log(Json j) => {
  for (final MapEntry(:key, :value) in (j['log'] as Map? ?? const {}).entries)
    if (value as int > 0) key as String: value,
};

/// A subtask, or one step of a goal.
class PlanStep {
  const PlanStep(this.text, {this.done = false});
  PlanStep.fromJson(Json j)
    : text = j['text'] as String,
      done = j['done'] as bool? ?? false;
  final String text;
  final bool done;

  Json toJson() => {'text': text, 'done': done};

  static List<PlanStep> list(Object? v) => [
    for (final s in v as List? ?? const []) PlanStep.fromJson(s as Json),
  ];
}

sealed class PlanItem {
  PlanItem(this.json)
    : id = json['id'] as String,
      createdAt = DateTime.tryParse('${json['created_at']}')?.toLocal();

  final Json json;
  final String id;
  final DateTime? createdAt; // null until the server has saved it

  /// The right class for [json], or null for a kind this version of the app
  /// doesn't know yet.
  static PlanItem? parse(Json json) => switch (json['kind']) {
    'task' => Task(json),
    'event' => Event(json),
    'habit' => Habit(json),
    'goal' => Goal(json),
    'list' => PlanList(json),
    'focus' => FocusSession(json),
    _ => null,
  };
}

class Task extends PlanItem {
  Task(super.json)
    : title = json['title'] as String,
      notes = json['notes'] as String? ?? '',
      date = parseDay(json['date']),
      time = parseTime(json['time']),
      minutes = json['minutes'] as int?,
      listId = json['list_id'] as String?,
      goalId = json['goal_id'] as String?,
      priority = json['priority'] as int? ?? 0,
      tags = [for (final t in json['tags'] as List? ?? const []) t as String],
      repeat = Repeat.fromJson(json),
      subtasks = PlanStep.list(json['subtasks']),
      doing = json['doing'] as bool? ?? false,
      doneAt = DateTime.tryParse('${json['done_at']}')?.toLocal(),
      log = _log(json),
      remind = json['remind'] as int?;

  final String title, notes;
  final DateTime? date; // a repeating task: the day it began
  final int? time, minutes;
  final String? listId, goalId;
  final int priority; // 0 none, 1 low, 2 medium, 3 high
  final List<String> tags;
  final Repeat repeat;
  final List<PlanStep> subtasks;
  final bool doing;
  final DateTime? doneAt;
  final Map<String, int> log; // repeating: the days it was done
  final int? remind; // minutes before its time

  bool get repeats => repeat.every != Every.none && date != null;

  bool isOn(DateTime day) => date != null && repeat.fallsOn(date!, day);

  /// Done, or for a repeating task: done on [day].
  bool doneOn(DateTime? day) =>
      repeats ? day != null && log.containsKey(dayKey(day)) : doneAt != null;
}

class Event extends PlanItem {
  Event(super.json)
    : title = json['title'] as String,
      notes = json['notes'] as String? ?? '',
      place = json['place'] as String? ?? '',
      date = parseDay(json['date'])!,
      endDate = parseDay(json['end_date']),
      start = parseTime(json['start']),
      end = parseTime(json['end']),
      color = json['color'] as String? ?? 'lilac',
      repeat = Repeat.fromJson(json),
      remind = json['remind'] as int?;

  final String title, notes, place;
  final DateTime date;
  final DateTime? endDate; // when it lasts more than a day
  final int? start, end; // none: all day
  final String color;
  final Repeat repeat;
  final int? remind;

  bool get repeats => repeat.every != Every.none;

  /// Days after its first one (0 = it ends the day it starts).
  late final int extraDays = endDate == null
      ? 0
      : math.max(0, daysBetween(date, endDate!));

  /// How many days after its first one it covers some of. One that ends at
  /// midnight doesn't touch the day after.
  late final int moreDays = start != null && end == 0
      ? math.max(0, extraDays - 1)
      : extraDays;

  /// When it ends on its last day; an hour long if that's not known.
  int get _endsAt => end ?? math.min(start! + 60, 1440);

  /// How long it takes; all day counts as an hour.
  int get minutes => start == null ? 60 : extraDays * 1440 + _endsAt - start!;

  /// The days on which an occurrence that covers [day] began, the latest
  /// first.
  Iterable<DateTime> _began(DateTime day) sync* {
    for (var i = 0; i <= moreDays; i++) {
      final began = addDays(day, -i);
      if (repeat.fallsOn(date, began)) yield began;
    }
  }

  /// The day the (latest) occurrence that covers [day] began; null if none
  /// does.
  DateTime? beganFor(DateTime day) => _began(day).firstOrNull;

  bool isOn(DateTime day) => beganFor(day) != null;

  /// What it takes up of [day], in minutes, and the day that began. There are
  /// two when a night shift ends and the next one begins. Nothing when it's
  /// all of the day.
  List<({DateTime began, int start, int end})> partsOn(DateTime day) => [
    if (start != null)
      for (final began in _began(day))
        if (_part(daysBetween(began, day)) case (
          final from,
          final to,
        ) when to - from < 1440)
          (began: began, start: from, end: to),
  ];

  (int, int) _part(int i) =>
      (i == 0 ? start! : 0, i == extraDays ? _endsAt : 1440);

  /// The part of [day] that the latest occurrence takes up; null when that's
  /// all of it.
  ({int start, int end})? hoursOn(DateTime day) =>
      switch (partsOn(day).firstOrNull) {
        final p? => (start: p.start, end: p.end),
        null => null,
      };
}

class Habit extends PlanItem {
  Habit(super.json)
    : name = json['name'] as String,
      emoji = json['emoji'] as String? ?? '✨',
      color = json['color'] as String? ?? 'mint',
      target = json['target'] as int? ?? 1,
      unit = json['unit'] as String? ?? '',
      days = [for (final d in json['days'] as List? ?? const []) d as int],
      time = parseTime(json['time']),
      log = _log(json),
      archived = json['archived'] as bool? ?? false;

  final String name, emoji, color, unit;
  final int target; // times a day
  final List<int> days; // none: every day
  final int? time; // when to remind
  final Map<String, int> log; // day -> how many times
  final bool archived;

  bool isOn(DateTime day) => days.isEmpty || days.contains(day.weekday);

  int countOn(DateTime day) => log[dayKey(day)] ?? 0;

  bool doneOn(DateTime day) => countOn(day) >= target;

  /// The first day it counts from: when it was made, or an earlier day that
  /// was ticked afterwards.
  DateTime since(DateTime today) {
    final made = createdAt == null ? today : dayOf(createdAt!);
    if (log.isEmpty) return made;
    final first = parseDay(
      log.keys.reduce((a, b) => a.compareTo(b) < 0 ? a : b),
    )!;
    return first.isBefore(made) ? first : made;
  }

  /// Done days in a row, up to [today]. Today only counts once it's done,
  /// and days it isn't planned for don't break the row.
  int streak(DateTime today) {
    var n = 0;
    final first = since(today);
    var day = doneOn(today) ? today : addDays(today, -1);
    for (; !day.isBefore(first); day = addDays(day, -1)) {
      if (!isOn(day)) continue;
      if (!doneOn(day)) break;
      n++;
    }
    return n;
  }

  /// The longest row of done days so far.
  int bestStreak(DateTime today) {
    var best = 0, n = 0;
    for (var d = since(today); !d.isAfter(today); d = addDays(d, 1)) {
      if (!isOn(d)) continue;
      if (doneOn(d)) {
        best = math.max(best, ++n);
      } else if (!sameDay(d, today)) {
        n = 0;
      }
    }
    return best;
  }

  /// How many of its days from [from] to [to] were done, and how many there
  /// were. Days before the habit existed, and an unfinished [today], don't
  /// count against it.
  ({int done, int of}) score(DateTime from, DateTime to, DateTime today) {
    final first = since(today);
    var done = 0, of = 0;
    for (
      var d = from.isBefore(first) ? first : from;
      !d.isAfter(to) && !d.isAfter(today);
      d = addDays(d, 1)
    ) {
      if (!isOn(d)) continue;
      final ok = doneOn(d);
      if (ok) done++;
      if (ok || !sameDay(d, today)) of++;
    }
    return (done: done, of: of);
  }
}

class Goal extends PlanItem {
  Goal(super.json)
    : title = json['title'] as String,
      notes = json['notes'] as String? ?? '',
      emoji = json['emoji'] as String? ?? '🎯',
      color = json['color'] as String? ?? 'lilac',
      due = parseDay(json['due']),
      steps = PlanStep.list(json['steps']),
      doneAt = DateTime.tryParse('${json['done_at']}')?.toLocal();

  final String title, notes, emoji, color;
  final DateTime? due;
  final List<PlanStep> steps;
  final DateTime? doneAt;
}

class PlanList extends PlanItem {
  PlanList(super.json)
    : name = json['name'] as String,
      emoji = json['emoji'] as String? ?? '📋',
      color = json['color'] as String? ?? 'sky';

  final String name, emoji, color;
}

class FocusSession extends PlanItem {
  FocusSession(super.json)
    : day = parseDay(json['day'])!,
      minutes = json['minutes'] as int,
      label = json['label'] as String? ?? '',
      taskId = json['task_id'] as String?;

  final DateTime day;
  final int minutes;
  final String label;
  final String? taskId;
}
