import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/telegram/song.dart';

/// What [ask] answers, now and after [changes], with a [rest] in between.
Stream<T> steady<T>(
  Stream<void> changes,
  Future<T> Function() ask, {
  required bool Function(T a, T b) same,
  required Duration Function(T now) rest,
}) {
  late final StreamController<T> out;
  StreamSubscription<void>? source;
  Timer? resting;
  T? last;
  var late = true, asking = false, some = false;

  Future<void> go() async {
    if (!late || asking || resting != null || out.isClosed) return;
    if (out.isPaused || !out.hasListener) return;
    late = false;
    asking = true;
    var wait = Duration.zero;
    try {
      final now = await ask();
      if (out.isClosed || !out.hasListener) return;
      wait = rest(now);
      if (!some || !same(last as T, now)) {
        some = true;
        out.add(last = now);
      }
    } catch (error, stack) {
      if (!out.isClosed && out.hasListener) out.addError(error, stack);
    } finally {
      asking = false;
    }
    if (out.isClosed || !out.hasListener) return;
    if (wait == Duration.zero) return go();
    resting = Timer(wait, () {
      resting = null;
      unawaited(go());
    });
  }

  out = StreamController(
    sync: true,
    onListen: () {
      source = changes.listen(
        (_) {
          late = true;
          unawaited(go());
        },
        onDone: () {
          resting?.cancel();
          unawaited(out.close());
        },
      );
      unawaited(go());
    },
    onResume: () => unawaited(go()),
    onCancel: () {
      resting?.cancel();
      return source?.cancel();
    },
  );
  return out.stream;
}

extension Calm<T> on Stream<List<T>> {
  /// Sends the first change at once and groups the ones right after it.
  Stream<List<T>> calm(bool Function(T a, T b) same) {
    late final StreamSubscription<List<T>> source;
    Timer? resting;
    List<T>? last;
    late final StreamController<List<T>> out;
    out = StreamController(
      sync: true,
      onListen: () => source = listen(
        (list) {
          source.pause();
          resting = Timer(const Duration(milliseconds: 400), source.resume);
          final before = last;
          if (before != null && alike(before, list, same)) return;
          out.add(last = list);
        },
        onError: out.addError,
        onDone: out.close,
      ),
      onPause: () => source.pause(),
      onResume: () => source.resume(),
      onCancel: () {
        resting?.cancel();
        return source.cancel();
      },
    );
    return out.stream;
  }
}

bool alike<T>(List<T> a, List<T> b, bool Function(T, T) same) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!same(a[i], b[i])) return false;
  }
  return true;
}

bool sameChat(Chat a, Chat b) =>
    a.id == b.id &&
    a.title == b.title &&
    a.kind == b.kind &&
    listEquals(a.photo, b.photo);

bool sameSong(Song a, Song b) =>
    a.key == b.key &&
    a.messageId == b.messageId &&
    a.uniqueId == b.uniqueId &&
    a.remoteId == b.remoteId &&
    a.title == b.title &&
    a.artist == b.artist &&
    a.mime == b.mime &&
    a.size == b.size &&
    a.duration == b.duration &&
    a.date == b.date &&
    a.fame == b.fame &&
    listEquals(a.tinyCover, b.tinyCover);
