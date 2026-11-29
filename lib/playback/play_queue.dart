/// A place in the queue. The same song can be in several entries.
class QueueEntry<T> {
  const QueueEntry(
    this.id,
    this.item, {
    this.added = false,
    this.byHand = false,
  });
  final int id;
  final T item;

  /// Added by hand and still waiting. A shuffle ends that.
  final bool added;

  /// Added by hand, so it isn't part of the list that plays.
  final bool byHand;
}

/// What plays and in which order. Every edit returns a new queue.
class PlayQueue<T> {
  PlayQueue.empty()
    : entries = const [],
      _original = const [],
      index = 0,
      shuffled = false,
      _nextId = 0;

  PlayQueue._(
    List<QueueEntry<T>> entries,
    List<int> original, {
    required this.index,
    required this.shuffled,
    required this._nextId,
  }) : entries = List.unmodifiable(entries),
       _original = List.unmodifiable(original);

  /// In play order.
  final List<QueueEntry<T>> entries;

  /// Ids in the order they had before shuffling.
  final List<int> _original;

  final int index;
  final bool shuffled;
  final int _nextId;

  QueueEntry<T>? get current => entries.isEmpty ? null : entries[index];

  /// Songs added by hand that play before the list goes on.
  late final List<QueueEntry<T>> waiting = List.unmodifiable(
    entries.skip(index + 1).takeWhile((e) => e.added),
  );

  QueueEntry<T>? get upNext => advance()?.current;

  /// The queue after the current song ends. Null means stop.
  PlayQueue<T>? advance() => skipNext();

  PlayQueue<T>? skipNext() => _step(1);

  PlayQueue<T>? _step(int by) {
    if (entries.isEmpty) return null;
    final to = index + by;
    if (to >= 0 && to < entries.length) return jumpTo(entries[to].id);
    return null;
  }

  /// Songs added by hand come along, unless you jump to one of them.
  PlayQueue<T> jumpTo(int id) {
    final to = _find(id);
    if (to < 0) return this;
    final there = _copy(index: to);
    return to == index || waiting.any((e) => e.id == id)
        ? there
        : there._followedBy(waiting);
  }

  PlayQueue<T> _followedBy(List<QueueEntry<T>> next) {
    if (next.isEmpty) return this;
    final now = current!.id, ids = {for (final e in next) e.id};
    final list = [
      for (final e in entries)
        if (!ids.contains(e.id)) e,
    ];
    final order = [
      for (final id in _original)
        if (!ids.contains(id)) id,
    ];
    final at = list.indexWhere((e) => e.id == now);
    return _copy(
      entries: list..insertAll(at + 1, next),
      original: order..insertAll(order.indexOf(now) + 1, ids),
      index: at,
    );
  }

  int _find(int id) => entries.indexWhere((e) => e.id == id);

  PlayQueue<T> _copy({
    List<QueueEntry<T>>? entries,
    List<int>? original,
    int? index,
    bool? shuffled,
    int? nextId,
  }) => PlayQueue._(
    entries ?? this.entries,
    original ?? _original,
    index: index ?? this.index,
    shuffled: shuffled ?? this.shuffled,
    nextId: nextId ?? _nextId,
  );
}
