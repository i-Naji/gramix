import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// [checking] only looks for new songs.
enum IndexStage {
  idle,
  running,
  checking,
  waiting,
  retrying,
  done,
  failed,
  damaged,
}

/// [until] is set while Telegram makes us wait.
typedef IndexStatus = ({IndexStage stage, DateTime? until});

/// Finds the newest songs of every chat, one request at a time.
class Indexer {
  Indexer(
    this.client,
    this.library, {
    required this.busy,
    this.clock = DateTime.now,
    this.sleep = Future.delayed,
    ValueNotifier<IndexStatus>? status,
  }) : status = status ?? ValueNotifier((stage: IndexStage.idle, until: null));
  final TelegramClient client;
  final Library library;

  final bool Function() busy;
  final DateTime Function() clock;
  final Future<void> Function(Duration) sleep;

  static const _gap = Duration(milliseconds: 200);
  static const _breaks = [2, 10, 30, 60];

  final ValueNotifier<IndexStatus> status;

  Completer<void>? _stopped;
  Future<void>? _run;
  bool _again = false;

  Future<void> run() {
    _again = _run != null;
    return _run ??= _work().whenComplete(() => _run = null);
  }

  Future<void> stop() async {
    if (_stopped case final stopped? when !stopped.isCompleted) {
      stopped.complete();
    }
    await _run;
  }

  Future<void> _work() async {
    final stopped = _stopped = Completer<void>();
    var stage = IndexStage.failed;
    try {
      _show(IndexStage.running);
      do {
        _again = false;
        await _chats(stopped);
        await _pages(stopped);
      } while (_again && !stopped.isCompleted);
      stage = stopped.isCompleted ? IndexStage.idle : IndexStage.done;
    } catch (_) {
      // The next connection tries again.
      if (stopped.isCompleted) stage = IndexStage.idle;
    }
    _show(stage);
  }

  Future<void> _chats(Completer<void> stopped) async {
    final all = await _ask(stopped, client.everyChat);
    if (all == null) return;
    final known = await library.chatIds();
    final found = <Chat>[];
    for (final id in all) {
      if (stopped.isCompleted) return;
      if (known.contains(id)) continue;
      final chat = await _ask(stopped, () => client.chat(id));
      if (chat != null) found.add(chat);
    }
    await library.save([], chats: found);
  }

  /// Goes through the posts of all chats.
  Future<void> _pages(Completer<void> stopped) async {
    var next = '';
    while (!stopped.isCompleted) {
      final page = await _ask(stopped, () => client.audio(offset: next));
      if (page == null) return;
      await library.save(page.songs);
      if (page.next.isEmpty || page.next == next) return;
      next = page.next;
      await _pause(_gap, stopped);
    }
  }

  /// Asks until there is an answer. Only refusals count towards [tries].
  Future<T?> _ask<T>(
    Completer<void> stopped,
    Future<T> Function() request, {
    int tries = 4,
  }) async {
    var failures = 0, refusals = 0;
    while (!stopped.isCompleted) {
      if (busy()) {
        await _pause(_gap, stopped);
        continue;
      }
      try {
        final answer = await _unless(stopped, request());
        return stopped.isCompleted ? null : answer;
      } on FloodWait catch (error) {
        _show(IndexStage.waiting, until: clock().add(error.wait));
        await _pause(error.wait, stopped);
      } catch (error) {
        if (stopped.isCompleted) return null;
        if (error is! TimeoutException && ++refusals == tries) {
          throw error is Problem
              ? error
              : const Problem('Telegram\'s answer makes no sense.');
        }
        _show(IndexStage.retrying);
        final seconds = _breaks[failures.clamp(0, _breaks.length - 1)];
        failures++;
        await _pause(Duration(seconds: seconds), stopped);
      }
      _show(IndexStage.running);
    }
    return null;
  }

  Future<T> _unless<T>(Completer<void> stopped, Future<T> answer) => Future.any(
    [answer, stopped.future.then((_) => throw const Problem('Stopped.'))],
  );

  Future<void> _pause(Duration time, Completer<void> stopped) =>
      Future.any([sleep(time), stopped.future]);

  void _show(IndexStage stage, {DateTime? until}) =>
      status.value = (stage: stage, until: until);
}
