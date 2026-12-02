import '../models.dart';

const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String longDate(DateTime d) => '${weekdays[d.weekday - 1]}, ${monthsShort[d.month - 1]} ${d.day}';

String shortDate(DateTime d) => '${monthsShort[d.month - 1]} ${d.day}, ${d.year}';

String relativeDay(DateTime d, DateTime today) {
  final n = daysBetween(today, d);
  if (n == 0) return 'Today';
  if (n == -1) return 'Yesterday';
  if (n == 1) return 'Tomorrow';
  return longDate(d);
}
