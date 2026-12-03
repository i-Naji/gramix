import 'package:gramix/data/library/words.dart';

/// Filters a list by name and folds each name only once.
class Matches<T> {
  Matches(this.name, {this.folded = false});
  final String Function(T) name;

  /// The names went through [words] already.
  final bool folded;

  List<T>? _from;
  List<String> _names = const [];
  String? _want;
  List<T> _found = const [];

  List<T> of(List<T>? from, String text) {
    final want = words(text);
    if (identical(from, _from) && want == _want) return _found;
    if (!identical(from, _from)) {
      _from = from;
      _names = [
        ...?from?.map((each) => folded ? name(each) : words(name(each))),
      ];
    }
    _want = want;
    return _found = [
      for (final (i, name) in _names.indexed)
        if (name.contains(want)) from![i],
    ];
  }
}
