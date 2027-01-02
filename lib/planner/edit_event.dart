import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/common.dart';
import 'edit_parts.dart';
import 'format.dart';
import 'models.dart';
import 'planner.dart';
import 'store.dart';
import 'ui.dart';

/// Opens an event ([day] it was opened from), or a new one that starts with
/// [start].
Future<void> editEvent(
  BuildContext context,
  Planner planner, {
  Event? event,
  DateTime? day,
  Json start = const {},
}) => openEditor<Event>(
  context,
  planner.store,
  kind: 'event',
  item: event,
  start: event == null ? newEvent(planner.store, day, start) : const {},
  builder: (draft) => _EventEditor(planner, draft, event, day),
);

/// A new event: an hour long, at the next full hour when it's for today.
Json newEvent(PlannerStore store, DateTime? day, [Json start = const {}]) {
  final on = day ?? store.today;
  final hour = sameDay(on, store.today)
      ? (store.minuteNow ~/ 60 + 1).clamp(0, 22)
      : 9;
  return {
    'date': dayKey(on),
    'start': timeKey(hour * 60),
    'end': timeKey(hour * 60 + 60),
    'remind': 10,
    'color': 'lilac',
    ...start,
  };
}

/// Deletes [event]. A repeating one asks: [day], or every one.
Future<bool> deleteEvent(
  BuildContext context,
  PlannerStore store,
  Event event,
  DateTime? day,
) async {
  final began = day == null ? null : event.beganFor(day);
  if (event.repeats && began != null) {
    final which = await confirm(
      context,
      title: 'Delete this event?',
      text:
          '"${event.title}" repeats: '
          '${midSentence(repeatLabel(event.repeat.every, days: event.repeat.days, start: event.date))}.',
      yes: 'Only ${midDayLabel(began, store.today)}',
      other: 'Every time',
    );
    if (which == null) return false;
    if (which == 1) {
      store.skipDay(
        event,
        began,
        'Deleted for ${midDayLabel(began, store.today)}',
      );
      return true;
    }
  }
  store.remove(event, 'Event deleted');
  return true;
}

class _EventEditor extends StatefulWidget {
  const _EventEditor(this.planner, this.draft, this.event, this.day);
  final Planner planner;
  final Draft draft;
  final Event? event;
  final DateTime? day;

  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends EditorState<_EventEditor> {
  @override
  Draft get draft => widget.draft;
  @override
  Planner get planner => widget.planner;

  bool get _isNew => widget.event == null;
  bool get _allDay => now['start'] == null;

  @override
  DateTime? get openedOn => switch (widget.day) {
    final day? => widget.event?.beganFor(day),
    null => null,
  };

  /// Days after the first one.
  int get _more => switch (day('end_date')) {
    final last? => math.max(0, daysBetween(day('date')!, last)),
    null => 0,
  };

  void _setMore(int days) => draft.set(
    'end_date',
    days > 0 ? dayKey(addDays(day('date')!, days)) : null,
  );

  /// It ends the next day only because its end is before its start. That's
  /// over when the end is after the start again.
  late bool _night = _overnight;
  bool get _overnight =>
      !_allDay && _more == 1 && (time('end') ?? 1440) <= time('start')!;

  void _setAllDay(bool on) => setState(() {
    if (on) {
      if (_night) _setMore(0);
      draft
        ..set('start', null)
        ..set('end', null);
      // "10 min before" midnight helps nobody: the day before does.
      if (now['remind'] != null) now['remind'] = 1440;
    } else {
      now['start'] = timeKey(9 * 60);
      now['end'] = timeKey(10 * 60);
      if (now['remind'] != null) now['remind'] = 10;
    }
  });

  /// Starts at [start] and is as long as it was.
  void _startAt(int start) => setState(() {
    final was = time('start')!;
    final long = _more * 1440 + (time('end') ?? was + 60) - was;
    _lasts(start, long > 0 ? long : 60);
  });

  void _lasts(int start, int minutes) {
    draft.set('end_date', null);
    now.addAll(eventHours(day('date')!, start, minutes));
    _night = _overnight;
  }

  void _endAt(int end) => setState(() {
    final start = time('start')!;
    now['end'] = timeKey(end);
    if (_more == 0 && end <= start) {
      _setMore(1); // the next day
      _night = true;
    } else if (_night && end > start) {
      _setMore(0);
      _night = false;
    }
  });

  void _endOn(DateTime last) => setState(() {
    _setMore(daysBetween(day('date')!, last));
    _night = false;
    if (_allDay || _more > 0) return;
    final start = time('start')!;
    if ((time('end') ?? 1440) <= start) _lasts(start, 60);
  });

  @override
  void moveTo(DateTime to) {
    final more = _more;
    super.moveTo(to);
    _setMore(more);
  }

  Future<void> _delete() async {
    if (await deleteEvent(context, store, widget.event!, widget.day) &&
        mounted) {
      draft.dropped = true;
      Navigator.pop(context);
    }
  }

  Widget _when(String label, String dayField, String timeField) {
    final end = dayField == 'end_date';
    final d = end ? addDays(day('date')!, _more) : day('date')!;
    final t = time(timeField);
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Icon(
            end ? Icons.flag_outlined : Icons.event_rounded,
            size: 19,
            color: TC.muted,
          ),
          const SizedBox(width: 12),
          Text(label, style: inter(size: 14.5, weight: FontWeight.w500)),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: _value(
                    dayLabel(d, store.today),
                    '$label day',
                    () async {
                      final picked = await pickDay(
                        context,
                        today: store.today,
                        day: d,
                      );
                      final to = picked?.day;
                      if (to == null || !mounted) return;
                      end ? _endOn(to) : setState(() => moveTo(to));
                    },
                  ),
                ),
                if (!_allDay) ...[
                  const SizedBox(width: 6),
                  _value(clock(t ?? 0), '$label time', () async {
                    final picked = await pickTime(context, time: t);
                    if (picked == null || !mounted) return;
                    end ? _endAt(picked) : _startAt(picked);
                  }),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _value(String text, String label, VoidCallback onTap) => Pressable(
    onTap: onTap,
    label: '$label: $text',
    radius: 17,
    lift: false,
    child: Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: BoxDecoration(
        color: TC.track,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: inter(size: 13.5, weight: FontWeight.w700),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SheetBody(
    title: _isNew ? 'New event' : 'Event',
    actions: [
      if (!_isNew)
        DotButton(
          icon: Icons.delete_outline_rounded,
          label: 'Delete event',
          iconColor: TC.danger,
          onTap: _delete,
        ),
    ],
    buttons: [
      Expanded(
        child: PillButton(
          label: _isNew ? 'Add event' : 'Save',
          icon: _isNew ? Icons.add_rounded : null,
          enabled: now['title'] != null,
          onTap: () => Navigator.pop(context, true),
        ),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        nameBox('title', "What's happening?", autofocus: _isNew, lines: 4),
        const SizedBox(height: 14),
        ColorRow(
          value: now['color'] as String? ?? 'lilac',
          onPick: (c) => set('color', c),
        ),
        const FieldLabel('When'),
        SwitchRow(
          icon: Icons.wb_sunny_outlined,
          label: 'All day',
          value: _allDay,
          onChanged: _setAllDay,
        ),
        _when('Starts', 'date', 'start'),
        _when('Ends', 'end_date', 'end'),
        ...repeatRows(),
        remindRow(),
        const FieldLabel('Details'),
        SheetField(
          controller: box('place'),
          hint: 'Place or link',
          maxLength: 200,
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
