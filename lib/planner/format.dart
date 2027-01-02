// Days, times and lengths as people say them.
import 'models.dart';

const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

const weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

String monthName(DateTime d) => monthNames[d.month - 1];
String shortMonth(DateTime d) => monthName(d).substring(0, 3);
String weekdayName(DateTime d) => weekdayNames[d.weekday - 1];
String shortWeekday(DateTime d) => weekdayName(d).substring(0, 3);

/// "5 pm", "5:30 pm".
String clock(int minutes) {
  final h = minutes ~/ 60 % 24, m = minutes % 60;
  final hour = h % 12 == 0 ? 12 : h % 12;
  final past = m == 0 ? '' : ':${m.toString().padLeft(2, '0')}';
  return '$hour$past ${h < 12 ? 'am' : 'pm'}';
}

/// "9 – 10:30 am", "11 am – 1 pm".
String clockSpan(int start, int end) {
  final a = clock(start), b = clock(end);
  final sameHalf = a.substring(a.length - 2) == b.substring(b.length - 2);
  return '${sameHalf ? a.substring(0, a.length - 3) : a} – $b';
}

/// "45 min", "2 h", "1 h 30 min".
String length(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// "4 Jan", or "4 Jan 2028" in another year than [today].
String shortDate(DateTime d, DateTime today) =>
    '${d.day} ${shortMonth(d)}${d.year == today.year ? '' : ' ${d.year}'}';

/// "Today", "Tomorrow", "Yesterday", "Friday" within the week ahead, else
/// "Mon 4 Jan".
String dayLabel(DateTime d, DateTime today) => switch (daysBetween(today, d)) {
  0 => 'Today',
  1 => 'Tomorrow',
  -1 => 'Yesterday',
  > 1 && < 7 => weekdayName(d),
  _ => '${shortWeekday(d)} ${shortDate(d, today)}',
};

/// A label of these in the middle of a sentence: "every Mon, Wed".
String midSentence(String label) =>
    label.replaceRange(0, 1, label[0].toLowerCase());

/// [dayLabel] for the middle of a sentence: "today", "Friday".
String midDayLabel(DateTime d, DateTime today) {
  final label = dayLabel(d, today);
  return daysBetween(today, d).abs() < 2 ? label.toLowerCase() : label;
}

/// "1 task", "3 tasks".
String count(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

/// "Every day", "Every Mon, Wed", "Every month on the 31st".
String repeatLabel(
  Every every, {
  List<int> days = const [],
  DateTime? start,
}) => switch (every) {
  Every.none => "Doesn't repeat",
  Every.daily => 'Every day',
  Every.weekdays => 'Every weekday',
  Every.weekly when days.length == 7 => 'Every day',
  Every.weekly when days.isNotEmpty =>
    'Every ${days.map((d) => weekdayNames[d - 1].substring(0, 3)).join(', ')}',
  Every.weekly => start == null ? 'Every week' : 'Every ${weekdayName(start)}',
  Every.monthly =>
    start == null ? 'Every month' : 'Monthly on the ${ordinal(start.day)}',
  Every.yearly =>
    start == null
        ? 'Every year'
        : 'Every year on ${start.day} ${shortMonth(start)}',
};

String ordinal(int n) {
  final end = n % 100 >= 11 && n % 100 <= 13
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$end';
}

/// "At the time", "10 min before", "1 day before".
String remindLabel(int? minutes) => switch (minutes) {
  null => 'No reminder',
  0 => 'At the time',
  final m when m % 1440 == 0 => '${count(m ~/ 1440, 'day')} before',
  final m => '${length(m)} before',
};
