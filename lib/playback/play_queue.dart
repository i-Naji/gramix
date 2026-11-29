import 'dart:math';

enum Repeat { off, all, one }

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

  QueueEntry<T> _as({required bool added}) => added == this.added
      ? this
      : QueueEntry(id, item, added: added, byHand: byHand);
}

/// What plays and in which order. Every edit returns a new queue.
class PlayQueue<T> {
  PlayQueue.empty()
    : entries = const [],
      _original = const [],
      index = 0,
      shuffled = false,
      repeat = Repeat.off,
      _nextId = 0;

  PlayQueue._(
    List<QueueEntry<T>> entries,
    List<int> original, {
    required this.index,
    required this.shuffled,
    required this.repeat,
    required this._nextId,
  }) : entries = List.unmodifiable(entries),
       _original = List.unmodifiable(original);

  /// [added], [byHand] and [order] are places in [items].
  factory PlayQueue.of(
    List<T> items, {
    int start = 0,
    bool shuffle = false,
    Set<int> added = const {},
    Set<int> byHand = const {},
    List<int>? order,
    Random? random,
  }) {
    if (items.isEmpty) return PlayQueue.empty();
    final mixed =
        order != null &&
        order.length == items.length &&
        order.toSet().containsAll([for (var i = 0; i < items.length; i++) i]);
    final queue = PlayQueue<T>._(
      [
        for (final (i, item) in items.indexed)
          QueueEntry(
            i,
            item,
            added: added.contains(i),
            byHand: added.contains(i) || byHand.contains(i),
          ),
      ],
      mixed ? order : [for (var i = 0; i < items.length; i++) i],
      index: start.clamp(0, items.length - 1),
      shuffled: mixed,
      repeat: Repeat.off,
      nextId: items.length,
    );
    return shuffle ? queue.withShuffle(true, random: random) : queue;
  }

  /// In play order.
  final List<QueueEntry<T>> entries;

  /// Ids in the order they had before shuffling.
  final List<int> _original;

  /// The same as places in [entries]. Null while nothing is shuffled.
  List<int>? get order {
    if (!shuffled) return null;
    final places = {for (final (i, e) in entries.indexed) e.id: i};
    return [for (final id in _original) places[id]!];
  }

  final int index;
  final bool shuffled;
  final Repeat repeat;
  final int _nextId;

  QueueEntry<T>? get current => entries.isEmpty ? null : entries[index];

  /// Songs added by hand that play before the list goes on.
  late final List<QueueEntry<T>> waiting = List.unmodifiable(
    entries.skip(index + 1).takeWhile((e) => e.added),
  );

  QueueEntry<T>? get upNext => advance()?.current;

  /// The queue after the current song ends. Null means stop.
  PlayQueue<T>? advance() =>
      repeat == Repeat.one && entries.isNotEmpty ? this : skipNext();

  PlayQueue<T>? skipNext() => _step(1);
  PlayQueue<T>? skipPrevious() => _step(-1);

  PlayQueue<T>? _step(int by) {
    if (entries.isEmpty) return null;
    final to = index + by;
    if (to >= 0 && to < entries.length) return jumpTo(entries[to].id);
    if (repeat != Repeat.all) return null;
    return jumpTo(entries[to % entries.length].id);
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

  PlayQueue<T> playNext(T item) => _add(item, after: 0);

  PlayQueue<T> addLast(T item) => _add(item, after: waiting.length);

  PlayQueue<T> _add(T item, {required int after}) {
    final entry = QueueEntry(_nextId, item, added: true, byHand: true);
    if (entries.isEmpty) {
      return _copy(entries: [entry], original: [entry.id], nextId: _nextId + 1);
    }
    final at = index + after;
    return _copy(
      entries: [...entries]..insert(at + 1, entry),
      original: [..._original]
        ..insert(_original.indexOf(entries[at].id) + 1, entry.id),
      nextId: _nextId + 1,
    );
  }

  /// Takes the songs that wait in [old] along to this list.
  PlayQueue<T> withWaitingOf(PlayQueue<T> old) =>
      old.waiting.fold(this, (queue, e) => queue.addLast(e.item));

  PlayQueue<T> addAll(List<T> items) => _copy(
    entries: [
      ...entries,
      for (final (i, item) in items.indexed) QueueEntry(_nextId + i, item),
    ],
    original: [
      ..._original,
      for (var i = 0; i < items.length; i++) _nextId + i,
    ],
    nextId: _nextId + items.length,
  );

  PlayQueue<T> trim(int keep) {
    final cut = index - keep;
    if (cut <= 0) return this;
    final gone = {for (final e in entries.take(cut)) e.id};
    return _copy(
      entries: entries.sublist(cut),
      original: [
        for (final id in _original)
          if (!gone.contains(id)) id,
      ],
      index: keep,
    );
  }

  /// Puts [items] after the current song and what was added by hand.
  PlayQueue<T> goOnWith(List<T> items) {
    final left = [...entries.take(index + 1), ...waiting];
    return _copy(
      entries: left,
      original: [for (final e in left) e.id],
      shuffled: false,
    ).addAll(items);
  }

  PlayQueue<T> reversed() => entries.isEmpty
      ? this
      : _copy(
          entries: [...entries.reversed],
          original: shuffled
              ? [..._original.reversed]
              : [for (final e in entries.reversed) e.id],
          index: entries.length - 1 - index,
        )._followedBy(waiting);

  PlayQueue<T> remove(int id) {
    final at = _find(id);
    if (at < 0) return this;
    final left = [...entries]..removeAt(at);
    final around = repeat == Repeat.all && at == index && at == left.length;
    return _copy(
      entries: left,
      original: [..._original]..remove(id),
      index: around
          ? 0
          : max(0, min(at < index ? index - 1 : index, left.length - 1)),
    );
  }

  PlayQueue<T> clearNext() => _only([...entries.take(index + 1), ...waiting]);

  PlayQueue<T> clearWaiting() => _only([
    ...entries.take(index + 1),
    ...entries.skip(index + 1 + waiting.length),
  ]);

  PlayQueue<T> _only(List<QueueEntry<T>> left) {
    final ids = {for (final e in left) e.id};
    return _copy(
      entries: left,
      original: [
        for (final id in _original)
          if (ids.contains(id)) id,
      ],
    );
  }

  /// [added] says on which side of the list it was dropped.
  PlayQueue<T> move(int from, int to, {bool? added}) {
    final last = entries.length - 1;
    if (from < 0 || to < 0 || from > last || to > last) return this;
    final playing = current!.id;
    final list = [...entries];
    final moved = list.removeAt(from);
    list.insert(to, moved._as(added: added ?? moved.added));
    return _copy(
      entries: list,
      original: shuffled ? null : [for (final e in list) e.id],
      index: list.indexWhere((e) => e.id == playing),
    );
  }

  PlayQueue<T> withRepeat(Repeat value) => _copy(repeat: value);

  PlayQueue<T> withShuffle(bool on, {Random? random}) {
    final now = current;
    if (now == null || on == shuffled) return _copy(shuffled: on);
    if (on) {
      final next = {for (final e in waiting) e.id};
      final rest = [
        for (final e in entries)
          if (e.id != now.id && !next.contains(e.id)) e._as(added: false),
      ]..shuffle(random);
      return _copy(
        entries: [now, ...waiting, ...rest],
        index: 0,
        shuffled: true,
      );
    }
    final byId = {for (final e in entries) e.id: e};
    return _copy(
      entries: [for (final id in _original) byId[id]!],
      index: _original.indexOf(now.id),
      shuffled: false,
    )._followedBy(waiting);
  }

  int _find(int id) => entries.indexWhere((e) => e.id == id);

  PlayQueue<T> _copy({
    List<QueueEntry<T>>? entries,
    List<int>? original,
    int? index,
    bool? shuffled,
    Repeat? repeat,
    int? nextId,
  }) => PlayQueue._(
    entries ?? this.entries,
    original ?? _original,
    index: index ?? this.index,
    shuffled: shuffled ?? this.shuffled,
    repeat: repeat ?? this.repeat,
    nextId: nextId ?? _nextId,
  );
}
