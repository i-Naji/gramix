import 'dart:math';

typedef Span = ({int start, int end});

Span? byteRange(String? range, int length) {
  if (length <= 0) return null;
  if (range == null) return (start: 0, end: length);
  final m = RegExp(
    r'^bytes=(\d*)-(\d*)$',
    caseSensitive: false,
  ).firstMatch(range.trim());
  if (m == null) return null;
  if (m[1]!.isEmpty) {
    final suffix = int.tryParse(m[2]!);
    if (suffix == null || suffix <= 0) return null;
    return (start: max(length - suffix, 0), end: length);
  }
  final start = int.tryParse(m[1]!);
  final last = m[2]!.isEmpty ? length - 1 : int.tryParse(m[2]!);
  if (start == null || start >= length || last == null || last < start) {
    return null;
  }
  return (start: start, end: min(last, length - 1) + 1);
}
