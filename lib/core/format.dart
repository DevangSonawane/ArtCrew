import 'l10n.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Indian number grouping: 124500 -> ₹1,24,500
String money(num value) {
  final n = value.round();
  final neg = n < 0;
  var s = n.abs().toString();
  if (s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    s = '${parts.join(',')},$last3';
  }
  return '${neg ? '-' : ''}₹$s';
}

String monthShort(int m) => tr(_months[m - 1]);
String monthLong(int m) => tr(_monthsLong[m - 1]);

/// The server's "2026-12" as "December 2026". Anything else is left as it is.
String monthYearLabel(String ym) {
  final m = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])').firstMatch(ym);
  return m == null ? ym : '${monthLong(int.parse(m[2]!))} ${m[1]}';
}
String weekdayShort(DateTime d) => tr(_days[d.weekday - 1]);

/// "Tue, 26 Nov"
String dateLabel(DateTime d) => '${weekdayShort(d)}, ${d.day} ${monthShort(d.month)}';

/// "10:00 AM"
String timeLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// 0–24; 24 is midnight at the end of the day.
String hourLabel(int hour) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h:00 ${hour % 24 < 12 ? 'AM' : 'PM'}';
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String relativeDay(DateTime d) {
  final today = dayOnly(DateTime.now());
  final diff = dayOnly(d).difference(today).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Tomorrow');
  if (diff == -1) return tr('Yesterday');
  return dateLabel(d);
}

String timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inSeconds < 60) return tr('Just now');
  if (diff.inMinutes < 60) return tr('{0}m ago', [diff.inMinutes]);
  if (diff.inHours < 24) return tr('{0}h ago', [diff.inHours]);
  if (diff.inDays < 7) return tr('{0}d ago', [diff.inDays]);
  return dateLabel(d);
}

String greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return tr('Good morning');
  if (h < 17) return tr('Good afternoon');
  return tr('Good evening');
}

String initials(String name) {
  final p = name.trim().split(RegExp(r'\s+'));
  if (p.length == 1) return p.first.substring(0, 1).toUpperCase();
  return (p.first[0] + p.last[0]).toUpperCase();
}
