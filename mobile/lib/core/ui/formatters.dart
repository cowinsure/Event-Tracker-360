import 'package:intl/intl.dart';

String percent(double value) => '${value.round()}%';

/// "just now", "12 min ago", "3 h ago", then a date.
String relativeTime(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final diff = current.difference(time);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return DateFormat('EEE HH:mm').format(time);
  return DateFormat('d MMM, HH:mm').format(time);
}

String clockTime(DateTime time) => DateFormat('HH:mm').format(time);

String dayHeading(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(time.year, time.month, time.day);
  final delta = today.difference(day).inDays;
  if (delta == 0) return 'Today';
  if (delta == 1) return 'Yesterday';
  return DateFormat('EEEE, d MMM').format(time);
}

String dateRange(DateTime? start, DateTime? end) {
  final f = DateFormat('d MMM');
  if (start == null && end == null) return '';
  if (end == null) return 'From ${f.format(start!)}';
  if (start == null) return 'Until ${f.format(end)}';
  return '${f.format(start)} – ${f.format(end)}';
}

String quantity(double value, String unit) {
  final n = value == value.roundToDouble() ? value.toInt().toString() : value.toStringAsFixed(2);
  return unit.isEmpty ? n : '$n $unit';
}
