String clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';

/// `5,000`.
String grouped(int count) =>
    '$count'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// `1 song`, `5,000 songs`.
String songCount(int count) =>
    count == 1 ? '1 song' : '${grouped(count)} songs';

/// `950`, `12.4K`, `3M`.
String shortCount(int count) {
  if (count < 1000) return '$count';
  final (part, unit) = count < 999950
      ? (count / 1000, 'K')
      : (count / 1000000, 'M');
  final digits = part.toStringAsFixed(part < 99.95 ? 1 : 0);
  return '${digits.replaceFirst('.0', '')}$unit';
}

/// `8 MB`, `1.2 GB`.
String room(int bytes) {
  final mb = bytes / (1024 * 1024);
  if (mb < 1) return bytes == 0 ? '0 MB' : '1 MB';
  return mb < 1000
      ? '${mb.round()} MB'
      : '${(mb / 1024).toStringAsFixed(1)} GB';
}

/// `42 minutes`, `14 hours`.
String listeningTime(Duration length) {
  String many(int n, String unit) => n == 1 ? '1 $unit' : '$n ${unit}s';
  return length.inMinutes < 60
      ? many(length.inMinutes, 'minute')
      : many((length.inMinutes / 60).round(), 'hour');
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// `14 December`, with the year if it is another one.
String day(int seconds, {DateTime? now}) {
  final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final short = '${date.day} ${_months[date.month - 1]}';
  return date.year == (now ?? DateTime.now()).year
      ? short
      : '$short ${date.year}';
}
