// Reminders while Thinklet is open: a card over the page, a soft sound, and
// the browser's own notification when the user has allowed those.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../notify.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'editors.dart';
import 'format.dart';
import 'habits.dart';
import 'models.dart';
import 'planner.dart';
import 'rows.dart';
import 'store.dart';
import 'ui.dart';

/// A task, event or habit that it's time for.
class Due {
  const Due(this.item, this.day, this.start, this.before);
  final PlanItem item;
  final DateTime day;
  final int start; // minutes after midnight
  final int before; // how long before that to tell

  /// The same each time the clock is looked at, until its time is changed.
  String get key => '${item.id} ${dayKey(day)} ${timeKey(start)} $before';

  /// When to tell.
  DateTime get at => DateTime(day.year, day.month, day.day, 0, start - before);

  /// When it's too late to tell: an hour after it began, or when its day is
  /// over.
  DateTime get until =>
      DateTime(day.year, day.month, day.day, 0, _allDay ? 1440 : start + 60);

  bool get _allDay => switch (item) {
    final Event e => e.start == null,
    _ => false,
  };

  String get title => switch (item) {
    final Task t => t.title,
    final Event e => e.title,
    final Habit h => h.name,
    _ => '',
  };

  /// "In 10 min, 5 pm", "Now", "Tomorrow, all day".
  String when(DateTime now) {
    final left = DateTime(
      day.year,
      day.month,
      day.day,
      0,
      start,
    ).difference(DateTime(now.year, now.month, now.day, now.hour, now.minute));
    final m = left.inMinutes;
    if (item is Habit) return 'Time for your habit';
    final hour = _allDay ? 'all day' : clock(start);
    if (m >= 180 || _allDay) return '${dayLabel(day, dayOf(now))}, $hour';
    if (m > 0) return 'In ${length(m)}, $hour';
    return m == 0 ? 'Now, $hour' : '${length(-m)} ago, $hour';
  }
}

/// Looks at the clock every now and then, and keeps what's due until it's
/// done or put away.
class Reminders extends ChangeNotifier {
  Reminders(this._store, {required this.onOpen});

  final PlannerStore _store;

  /// The notification outside the app was clicked.
  final void Function(Due due) onOpen;

  static const _key = 'thinklet.reminded';
  static const _morning = 9 * 60; // when to tell about something all day
  static const snooze = Duration(minutes: 10);

  final due = <Due>[]; // on screen, the newest first
  final _told = <String>{};
  final _later = <Due, DateTime>{};
  Timer? _timer;

  Future<void> start() async {
    try {
      final p = await SharedPreferences.getInstance();
      _told.addAll(p.getStringList(_key) ?? const []);
    } catch (_) {
      // No storage: one may come twice after a reload.
    }
    if (_stopped) return;
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => check());
    check();
  }

  bool _stopped = false;

  @override
  void dispose() {
    _stopped = true;
    _timer?.cancel();
    super.dispose();
  }

  /// One look at the clock.
  void check() {
    _store.tick();
    if (!_store.loaded) return;
    final now = _store.clock();
    final before = due.length;
    due.removeWhere((d) => !isOpen(d));
    final fresh = [
      for (final d in _all(now))
        if (!d.at.isAfter(now) &&
            d.until.isAfter(now) &&
            !_later.keys.any((l) => l.key == d.key) &&
            _told.add(d.key))
          d,
      for (final MapEntry(:key, :value) in _later.entries.toList())
        if (!value.isAfter(now) && _later.remove(key) != null && isOpen(key))
          key,
    ];
    _told.addAll([for (final d in fresh) d.key]);
    if (fresh.isEmpty) {
      if (due.length != before) notifyListeners();
      return;
    }
    due.insertAll(0, fresh.reversed);
    notifyListeners();
    for (final d in fresh.take(3)) {
      Notifier.instance.show(d.title, d.when(now), onClick: () => onOpen(d));
    }
    Notifier.instance.chime();
    _save();
  }

  /// Everything with a reminder, as far ahead as one can be set.
  Iterable<Due> _all(DateTime now) sync* {
    for (var i = 0; i <= 7; i++) {
      final day = addDays(_store.today, i);
      for (final t in _store.tasksOn(day)) {
        if (t.done || t.task.time == null || t.task.remind == null) continue;
        yield Due(t.task, day, t.task.time!, t.task.remind!);
      }
      for (final e in _store.eventsOn(day)) {
        if (e.remind == null || !sameDay(e.beganFor(day)!, day)) continue;
        yield Due(e, day, e.start ?? _morning, e.remind!);
      }
    }
    for (final h in _store.habitsOn(_store.today)) {
      if (h.time == null || h.doneOn(_store.today)) continue;
      yield Due(h, _store.today, h.time!, 0);
    }
  }

  /// Whether it still needs doing, and at that time.
  bool isOpen(Due d) => switch (_store.item(d.item.id)) {
    final Task t => t.isOn(d.day) && t.time == d.start && !t.doneOn(d.day),
    final Event e =>
      e.beganFor(d.day) == d.day && (e.start ?? _morning) == d.start,
    final Habit h => !h.archived && h.time == d.start && !h.doneOn(d.day),
    _ => false,
  };

  void close(Due d) {
    due.remove(d);
    notifyListeners();
  }

  void later(Due d) {
    _later[d] = _store.clock().add(snooze);
    // Closed or reloaded before then: it's told again at the next start.
    _told.remove(d.key);
    _save();
    close(d);
  }

  /// Ticks it: a task, or one more of a habit.
  void done(Due d) {
    switch (_store.item(d.item.id)) {
      case final Task t when !t.doneOn(d.day):
        _store.toggle(TaskOn(t, d.day));
      case final Habit h:
        _store.setHabit(h, d.day, h.countOn(d.day) + 1);
      default:
    }
    close(d);
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      final all = [..._told];
      await p.setStringList(
        _key,
        all.sublist(all.length > 200 ? all.length - 200 : 0),
      );
    } catch (_) {}
  }
}

/// Opens what a reminder is about.
void openDue(BuildContext context, Planner planner, Due d) {
  switch (planner.store.item(d.item.id)) {
    case final Task t:
      editTask(context, planner, on: TaskOn(t, d.day));
    case final Event e:
      editEvent(context, planner, event: e, day: d.day);
    case final Habit h:
      showHabit(context, planner, h.id);
    default:
  }
}

/// The reminders on screen, over everything else of the page.
class ReminderCards extends StatelessWidget {
  const ReminderCards({
    super.key,
    required this.reminders,
    required this.planner,
  });
  final Reminders reminders;
  final Planner planner;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([reminders, planner.store]),
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Ticked or moved meanwhile: it's gone at once.
        for (final d in reminders.due.where(reminders.isOpen).take(3))
          Padding(
            key: ValueKey(d.key),
            padding: const EdgeInsets.only(bottom: 8),
            child: Rise(child: _card(context, d)),
          ),
      ],
    ),
  );

  Widget _card(BuildContext context, Due d) {
    final (emoji, color) = switch (d.item) {
      final Task t => (
        taskLook(t, planner.store).emoji,
        taskLook(t, planner.store).color,
      ),
      final Event e => (lookFor(e.title)?.emoji ?? '📅', e.color),
      final Habit h => (h.emoji, h.color),
      _ => ('⏰', 'lilac'),
    };
    final event = d.item is Event;
    final when = d.when(planner.store.clock());
    return Semantics(
      liveRegion: true,
      container: true,
      label: '${d.title}. $when', // read out as it comes
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(
          color: NightCard.color,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0x24FFFFFF)),
          boxShadow: TC.shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                EmojiTile(emoji, color: color, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Pressable(
                    onTap: () {
                      reminders.close(d);
                      openDue(context, planner, d);
                    },
                    label: 'Open ${d.title}',
                    radius: 12,
                    lift: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: inter(
                            size: 15,
                            height: 1.3,
                            weight: FontWeight.w700,
                            color: NightCard.text,
                          ),
                        ),
                        Text(
                          when,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(
                            size: 13,
                            height: 1.4,
                            color: NightCard.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                DotButton(
                  icon: Icons.close_rounded,
                  label: 'Put away',
                  size: 34,
                  color: Colors.transparent,
                  iconColor: NightCard.muted,
                  onTap: () => reminders.close(d),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (!event) ...[
                  _pill('Done', Icons.check_rounded, true, () {
                    reminders.done(d);
                  }),
                  const SizedBox(width: 8),
                ],
                _pill('Again in 10 min', Icons.snooze_rounded, event, () {
                  reminders.later(d);
                }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(String text, IconData icon, bool main, VoidCallback onTap) {
    final fg = main ? Pastel.ink : NightCard.text;
    return Pressable(
      onTap: onTap,
      label: text,
      radius: 17,
      lift: false,
      child: Container(
        height: 34,
        padding: const EdgeInsets.fromLTRB(11, 0, 14, 0),
        decoration: BoxDecoration(
          color: main ? Pastel.of('lilac').vivid : const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(17),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(
              text,
              style: inter(size: 13, weight: FontWeight.w700, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
