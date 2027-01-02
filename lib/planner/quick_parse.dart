// Reads a line like "Dentist tomorrow 5pm for 30m !high #health" into a task.
// Also knows the common Hindi/Urdu words: aaj, kal, parso, subah 8 baje, roz.
//
// A word is only taken as a date or time when it clearly is one: "Morning
// walk", "Buy sun cream" and "Meet at 45 Main Street" stay as they are.
import 'models.dart';

/// What the line says. [title] is what's left after the parts below.
class QuickAdd {
  String title = '';
  DateTime? day;
  int? time; // minutes after midnight
  int? minutes; // how long
  int priority = 0; // 3 = high
  final tags = <String>[];
  Every every = Every.none;
  List<int> days = const [];
}

const _full = [
  'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', //
  'sunday',
];
const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', //
  'nov', 'dec',
];
const _night = 21 * 60;
const _partOfDay = {
  'morning': 9 * 60,
  'subah': 9 * 60,
  'dopahar': 13 * 60,
  'afternoon': 15 * 60,
  'evening': 18 * 60,
  'shaam': 18 * 60,
  'sham': 18 * 60,
  'night': _night,
  'raat': _night,
};

// Pieces of the patterns. Each starts after a space and ends before one, or
// before the comma or full stop that follows.
const _end = r'(?=[,.;!?]*\s)';
const _last = r'(?=[,.;!?]*\s+$)'; // nothing comes after it
const _num = r'(\d{1,2})(?:[:.](\d{2}))?';
const _half = r'([ap]m|[ap]\.m\.?)';
const _at = r'(?:at |from |by |@ ?)?';
const _part =
    r'(morning|afternoon|evening|night|subah|dopahar|shaam|sham|raat)';
const _hindiPart = r'(subah|dopahar|shaam|sham|raat)';
const _ofDay = '(?: $_part(?: ko)?)?'; // "Friday morning", "kal shaam ko"
const _and = r' ?(?:,|&|and|or|aur|to|till|-|–) ?';
const _on = r'\s(?:due )?(?:on |by |for |before |until |till )?';
const _anyDay =
    r'(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?';
const _month =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    r'aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _nth = r'(\d{1,2})(?:st|nd|rd|th)?';

final _spaces = RegExp(r'\s+');
final _marks = RegExp(r'[\s,.;:!?–-]');
final _edges = RegExp(r'^[\s,;–-]+|[\s,;–-]+$');
final _article = RegExp(r'\s(?:the|an?|of|my|your|our)$', caseSensitive: false);

int _weekday(String s) =>
    _full.indexWhere((d) => d.startsWith(s.toLowerCase().substring(0, 3))) + 1;

int _monthOf(String s) => _months.indexOf(s.toLowerCase().substring(0, 3)) + 1;

/// What an hour can mean, in minutes after midnight, the likeliest first: "5"
/// is 5 pm or 5 am, but "05:00", "17:00" and "5 am" are clear. Nothing when
/// it's no hour.
List<int> _hours(String hour, String? minute, String? half) {
  final h = int.parse(hour), m = int.parse(minute ?? '0');
  if (m > 59 || h > (half == null ? 23 : 12) || half != null && h == 0) {
    return const [];
  }
  final am = h % 12 * 60 + m, pm = am + 720;
  if (half != null) return [half.toLowerCase().startsWith('p') ? pm : am];
  if (h > 12 || hour.startsWith('0')) return [h * 60 + m];
  return h < 8 || h == 12 ? [pm, am] : [am, pm];
}

/// The hour [bare] (minutes after 12 o'clock, 0 to 719) in the part of the day
/// that's usually at [usual].
int _within(int usual, int bare) => switch (usual) {
  < 12 * 60 => bare,
  < 18 * 60 => bare < 10 * 60 ? bare + 720 : bare, // "dopahar 11:30"
  < _night => bare + 720,
  _ when bare < 60 => 1439, // 12 at night: the end of that day
  _ => bare < 5 * 60 ? bare : bare + 720,
};

/// Reads [text], typed at [now]. [chosen] is the day it's typed on, for a line
/// with a time but no day.
QuickAdd parseQuickAdd(String text, DateTime now, {DateTime? chosen}) {
  final out = QuickAdd();
  final today = dayOf(now);
  var rest = ' ${text.trim()} '.replaceAll(_spaces, ' ');

  /// Reads the first of these ways to say something that makes sense, and
  /// takes its words out of the line.
  T? read<T>(List<(String, T? Function(RegExpMatch m))> ways) {
    for (final (pattern, value) in ways) {
      final found = RegExp(pattern, caseSensitive: false, unicode: true);
      for (final m in found.allMatches(rest)) {
        final v = value(m);
        if (v == null) continue; // it only looked like it
        // A comma after it moves up to the word before.
        final space = ',.;!?'.contains(rest[m.end]) ? '' : ' ';
        rest = rest
            .replaceRange(m.start, m.end, space)
            .replaceAll(_spaces, ' ');
        return v;
      }
    }
    return null;
  }

  while (true) {
    final tag = read([(r'\s#(\p{L}[\p{L}\p{M}\p{N}_\-]*)', (m) => m[1])]);
    if (tag == null) break;
    out.tags.add(tag);
  }

  out.priority =
      read([
        (
          '\\s!(high|medium|med|low)$_end',
          (m) => switch (m[1]!.toLowerCase()) {
            'high' => 3,
            'low' => 1,
            _ => 2,
          },
        ),
        ('\\s[!p]([123])$_end', (m) => 4 - int.parse(m[1]!)),
        (r'\s(!{1,3})(?=\s)', (m) => m[1]!.length),
      ]) ??
      0;

  out.minutes = read([
    (
      '\\sfor (?:(half an)|an) hour( and a half)?$_end',
      (m) => m[1] != null ? 30 : (m[2] != null ? 90 : 60),
    ),
    (
      '\\sfor (?:(\\d{1,2}(?:\\.\\d)?) ?h(?:rs?|ours?)?)? ?'
          '(?:(\\d{1,3}) ?m(?:ins?|inutes?)?)?$_end',
      (m) {
        final n =
            (double.parse(m[1] ?? '0') * 60).round() + int.parse(m[2] ?? '0');
        return n > 0 && n <= 1440 ? n : null;
      },
    ),
  ]);

  /// Whether [m] is one of several: of "8am and 8pm" neither is the time.
  bool several(RegExpMatch m, String like) {
    bool has(String pattern, String text) =>
        RegExp(pattern, caseSensitive: false).hasMatch(text);
    return has('^$_and$like\\b', rest.substring(m.end)) ||
        has('\\b$like$_and\$', '${rest.substring(0, m.start)} ');
  }

  String? part; // of the day, if the line names one

  // ------------------------------------------------------------ repeats
  out.every =
      read([
        (
          '\\s(?:every ?day|har (?:roz|din)|roz(?:ana)?)$_end',
          (_) => Every.daily,
        ),
        (
          '\\s(?:every|har) $_part$_end',
          (m) {
            part = m[1];
            return Every.daily;
          },
        ),
        (
          '\\s(?:every weekday|(?:on )?weekdays|'
              'mon(?:day)? ?(?:-|–|to) ?fri(?:day)?)$_end',
          (_) => Every.weekdays,
        ),
        (
          '\\severy ($_anyDay(?:(?: ?, ?(?:and )?| and | ?& ?| )$_anyDay)*)'
              '$_ofDay$_end',
          (m) {
            part = m[2];
            out.days = {
              for (final d in RegExp(
                _anyDay,
                caseSensitive: false,
              ).allMatches(m[1]!))
                _weekday(d[0]!),
            }.toList()..sort();
            return Every.weekly;
          },
        ),
        (
          '\\severy (week|month|year)$_end',
          (m) => Every.values.byName('${m[1]!.toLowerCase()}ly'),
        ),
      ]) ??
      Every.none;

  // -------------------------------------------------------- day and time
  var dated = false; // "5 Jan" rather than "Friday"

  /// A real date, or null (31 February).
  DateTime? date(int y, int m, int d) {
    final t = DateTime(y, m, d);
    if (t.month != m || t.day != d) return null;
    dated = true;
    return t;
  }

  DateTime? dayMonth(int d, int m, String? year) {
    if (year != null && year.isNotEmpty) {
      final y = int.parse(year);
      return date(y < 100 ? 2000 + y : y, m, d);
    }
    // The next one. 29 February can be years away.
    for (var y = today.year; y < today.year + 9; y++) {
      final t = date(y, m, d);
      if (t != null && !t.isBefore(today)) return t;
    }
    return null;
  }

  /// Day, month, year; the other way round when only that can be.
  DateTime? slashes(RegExpMatch m) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    return b > 12 ? dayMonth(b, a, m[3]) : dayMonth(a, b, m[3]);
  }

  DateTime inDays(int n, String? of) {
    part ??= of;
    return addDays(today, n);
  }

  DateTime? weekday(RegExpMatch m) {
    // "Lunch in the sun", "Print the Friday report"
    if (_article.hasMatch(rest.substring(0, m.start))) return null;
    if (several(m, _anyDay)) return null;
    final which = m[1]?.trim().toLowerCase();
    final day = _weekday(m[2]!);
    return inDays(switch (which) {
      'this' when day == today.weekday => 0,
      'next' => 7 + day - today.weekday,
      _ => (day - today.weekday + 6) % 7 + 1,
    }, m[3]);
  }

  // "Fri 5pm drinks": short names are clear before a time.
  out.day = read([
    (
      '$_on()($_anyDay)$_ofDay(?= (?:$_at$_num ?$_half|at $_num)$_end)',
      weekday,
    ),
  ]);

  int? bare; // an hour that could be am or pm, in minutes after 12 o'clock

  int? at(String hour, String? minute, [String? half]) {
    final could = _hours(hour, minute, half);
    if (could.length > 1) bare = could.first % 720;
    return could.firstOrNull;
  }

  /// "3-4:30pm", "9am to 5", "22:00-06:00". Where it isn't said, the half of
  /// the day that makes it shortest: "11-1pm" starts in the morning.
  int? span(RegExpMatch m) {
    // "Pages 5 to 10" aren't hours.
    if (m[3] == null &&
        m[6] == null &&
        !m[0]!.contains(RegExp('from|:', caseSensitive: false))) {
      return null;
    }
    final starts = _hours(m[1]!, m[2], m[3]);
    final ends = _hours(m[4]!, m[5], m[6]);
    final open = starts.length > 1 && ends.length > 1;
    (int, int)? best;
    for (final start in open ? starts.take(1) : starts) {
      for (final end in ends) {
        final long = (end - start - 1) % 1440 + 1; // perhaps past midnight
        if (best == null || long < best.$2) best = (start, long);
      }
    }
    if (best == null) return null;
    if (open) bare = best.$1 % 720;
    out.minutes = best.$2;
    return best.$1;
  }

  out.time = read([
    ('\\s$_at$_num ?$_half? ?(?:-|–|to|till) ?$_num ?$_half?$_end', span),
    (
      '\\s$_at$_num ?$_half$_end',
      (m) => several(m, '$_at$_num ?$_half') ? null : at(m[1]!, m[2], m[3]),
    ),
    (
      '\\s(?:$_hindiPart (?:ko |ke )?)?$_num baje(?: $_hindiPart)?$_end',
      (m) {
        final t = at(m[2]!, m[3]);
        if (t != null) part ??= m[1] ?? m[4];
        return t;
      },
    ),
    ('\\s$_at(\\d{1,2}):(\\d{2})$_end', (m) => at(m[1]!, m[2])),
    for (final hour in [
      '(?:at |@ ?)$_num(?: o.?clock)?',
      '$_num o.?clock',
      '$_num(?= (?:in the|this|at) $_part)',
    ])
      ('\\s$hour$_end', (m) => at(m[1]!, m[2])),
    ('\\s(?:at |by )?noon$_end', (_) => 12 * 60),
    ('\\s(?:at|by) midnight$_end', (_) => 1439),
    (
      '\\sin (half an|an?|\\d{1,3}(?:\\.\\d)?) (hour|hr|min(?:ute)?)s?$_end',
      (m) {
        final n = switch (m[1]!.toLowerCase()) {
          'half an' => 0.5,
          'a' || 'an' => 1.0,
          final s => double.parse(s),
        };
        final hours = m[2]!.toLowerCase().startsWith('h');
        final t = now.add(Duration(minutes: (n * (hours ? 60 : 1)).round()));
        out.day = dayOf(t);
        return t.hour * 60 + t.minute;
      },
    ),
  ]);
  read([
    (
      '\\s(in the|this|at) $_part$_end',
      (m) {
        if (m[1]!.toLowerCase() == 'this') out.day = today;
        return part ??= m[2];
      },
    ),
  ]);

  out.day ??= read([
    ('$_on(?:day after tomorrow|parson?)$_ofDay$_end', (m) => inDays(2, m[1])),
    ('$_on(?:tomorrow|tmrw?|kal)$_ofDay$_end', (m) => inDays(1, m[1])),
    ('$_on(?:today|aaj)$_ofDay$_end', (m) => inDays(0, m[1])),
    ('\\stonight$_end', (_) => inDays(0, 'night')),
    (
      '\\sin (\\d{1,3}|an?|one|two|three) (day|week|month)s?$_end',
      (m) {
        final n = switch (m[1]!.toLowerCase()) {
          'a' || 'an' || 'one' => 1,
          'two' => 2,
          'three' => 3,
          final s => int.parse(s),
        };
        final month = DateTime(today.year, today.month + n);
        return switch (m[2]!.toLowerCase()) {
          'day' => addDays(today, n),
          'week' => addDays(today, 7 * n),
          _ => addDays(month, today.day.clamp(1, daysInMonth(month)) - 1),
        };
      },
    ),
    ('${_on}next week$_end', (_) => addDays(weekStart(today), 7)),
    ('${_on}next month$_end', (_) => DateTime(today.year, today.month + 1)),
    (
      '$_on(?:(next)|this|the) weekend$_end',
      (m) => m[1] != null
          ? addDays(weekStart(today), 7 + DateTime.saturday - 1)
          : addDays(today, (DateTime.saturday - today.weekday).clamp(0, 5)),
    ),
    (
      '\\s(?:(?:at|by|on) )?(?:the )?end of (?:the |this )?month$_end',
      (_) => DateTime(today.year, today.month + 1, 0),
    ),
    (
      '$_on(?:$_anyDay,? )?(?:the )?(?:$_nth$_and)?$_nth(?: of)? $_month'
          '(?:,? (\\d{4}))?$_end',
      // Of "5 to 10 Feb", neither.
      (m) => m[1] != null || several(m, '$_nth $_month')
          ? null
          : dayMonth(int.parse(m[2]!), _monthOf(m[3]!), m[4]),
    ),
    (
      '$_on(?:$_anyDay,? )?$_month $_nth(?:,? (\\d{4}))?$_end',
      (m) => dayMonth(int.parse(m[2]!), _monthOf(m[1]!), m[3]),
    ),
    (
      '$_on(\\d{4})-(\\d{1,2})-(\\d{1,2})$_end',
      (m) => date(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
    ),
    ('$_on(\\d{1,2})/(\\d{1,2})/(\\d{4}|\\d{2})$_end', slashes),
    ('$_on(\\d{1,2})[.-](\\d{1,2})[.-](\\d{4})$_end', slashes),
    // With no year it needs "on": "1/2 cup" isn't a day.
    ('\\s(?:on|by|due) (\\d{1,2})/(\\d{1,2})()$_end', slashes),
    (
      '\\s(?:on|by) the (\\d{1,2})(?:st|nd|rd|th)$_end',
      (m) {
        // In the next month that has it.
        for (var i = 0; i < 4; i++) {
          final month = DateTime(today.year, today.month + i);
          final t = date(month.year, month.month, int.parse(m[1]!));
          if (t != null && !t.isBefore(today)) return t;
        }
        return null;
      },
    ),
    // Short names only where they can't be another word.
    for (final day in [
      '$_on(next |this )?(${_full.join('|')})$_ofDay$_end',
      '\\s(?:on |by |due )(next |this )?($_anyDay)$_ofDay$_end',
      '\\s(next |this )($_anyDay)$_ofDay$_end',
      '\\s()($_anyDay)$_ofDay$_last',
    ])
      (day, weekday),
  ]);

  // "Report weekly", but not "Weekly report".
  if (out.every == Every.none) {
    out.every =
        read([
          (
            '\\s(dai|week|month|year)ly$_last',
            (m) => Every.values.byName('${m[1]!.toLowerCase()}ly'),
          ),
        ]) ??
        Every.none;
  }

  // ---------------------------------------------------------- together
  if (_partOfDay[part?.toLowerCase()] case final usual?) {
    if (out.time == null) {
      out.time = usual;
    } else if (bare case final hour?) {
      out.time = _within(usual, hour);
    }
    // "Tonight at 1" is after midnight.
    if (usual == _night && out.time! < 5 * 60 && !dated) {
      if (out.day case final day?) out.day = addDays(day, 1);
    }
  }

  // A time or a repeat needs a day: the first one that fits.
  if (out.day == null && (out.time != null || out.every != Every.none)) {
    final passed = out.time != null && out.time! <= now.hour * 60 + now.minute;
    final from = chosen != null && !sameDay(chosen, today)
        ? chosen
        : addDays(today, passed ? 1 : 0);
    final on = switch (out.every) {
      Every.weekdays => const [1, 2, 3, 4, 5],
      _ when out.days.isNotEmpty => out.days,
      _ => const [1, 2, 3, 4, 5, 6, 7],
    };
    out.day = [
      for (var i = 0; i < 7; i++) addDays(from, i),
    ].firstWhere((d) => on.contains(d.weekday));
  }

  out.title = rest.replaceAll(_edges, '');
  // Only a date or a tag typed: that's the title too.
  if (out.title.replaceAll(_marks, '').isEmpty) out.title = text.trim();
  return out;
}
