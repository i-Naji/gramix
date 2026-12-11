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
    ValueNotifier<IndexStatus>? status,
  }) : status = status ?? ValueNotifier((stage: IndexStage.idle, until: null));
  final TelegramClient client;
  final Library library;

  final bool Function() busy;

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
    final known = await library.chatIds();
    final found = <Chat>[];
    for (final id in await client.everyChat()) {
      if (stopped.isCompleted) return;
      if (known.contains(id)) continue;
      if (await client.chat(id) case final chat?) found.add(chat);
    }
    await library.save([], chats: found);
  }

  /// Goes through the posts of all chats.
  Future<void> _pages(Completer<void> stopped) async {
    var next = '';
    while (!stopped.isCompleted) {
      final page = await client.audio(offset: next);
      await library.save(page.songs);
      if (page.next.isEmpty || page.next == next) return;
      next = page.next;
    }
  }

  void _show(IndexStage stage, {DateTime? until}) =>
      status.value = (stage: stage, until: until);
}
