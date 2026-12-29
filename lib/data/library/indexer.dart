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

  /// Posts can show up in the search a little late.
  static const _overlap = 3600;

  final ValueNotifier<IndexStatus> status;

  Completer<void>? _stopped;
  Future<void>? _run;
  bool _again = false, _first = true;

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
      _first = await _isFirst();
      _show(IndexStage.running);
      var resumed = false, done = false;
      Future<bool>? listing;
      do {
        _again = false;
        final now = clock().millisecondsSinceEpoch ~/ 1000;
        final point = await library.point();
        // Listing thousands of chats is slow, so show some songs first.
        if (point.synced == 0) {
          await _taste(stopped);
          await _chats(stopped, needed: true);
        } else {
          listing ??= _chats(
            stopped,
            needed: false,
          ).then((found) => found, onError: (Object _) => false);
        }
        await _details(stopped);
        if (stopped.isCompleted) break;
        if (point.synced == 0) {
          await library.save(
            [],
            point: (next: '', since: 0, started: 0, synced: now),
          );
        } else {
          // A resumed run doesn't know what was posted in between.
          resumed = point.started != 0;
          await _pages(stopped);
        }
        _first = await _isFirst();
        if (!stopped.isCompleted) _show(IndexStage.running);
        done = resumed || await _histories(stopped);
        if (done && !resumed && !_again && listing != null) {
          if (await listing) done = false;
          listing = null;
        }
        if (done && !resumed && !_again && !stopped.isCompleted) {
          await library.trim();
        }
      } while ((resumed || _again || !done) && !stopped.isCompleted);
      stage = stopped.isCompleted ? IndexStage.idle : IndexStage.done;
    } catch (error) {
      // The next connection tries again.
      library.failed(error);
      if (stopped.isCompleted) stage = IndexStage.idle;
    }
    _show(library.damaged.value ? IndexStage.damaged : stage);
  }

  /// The open chat, which goes first.
  int? _open;
  bool _turnTo = false;

  void prefer(int chat) {
    _open = chat;
    _turnTo = true;
  }

  void release(int chat) {
    if (_open == chat) _open = null;
  }

  Future<bool> _isFirst() async =>
      (await library.point()).synced == 0 ||
      (await library.unfinished()).any((chat) => chat.from == 0);

  /// The place of each chat in Telegram's list.
  Map<int, int> _places = const {};

  /// Secret chats, which can't be searched.
  final _secret = <int>{};

  /// The newest songs of all chats.
  Future<void> _taste(Completer<void> stopped) async {
    if ((await library.chatIds()).isNotEmpty) return;
    try {
      final page = await _unless(
        stopped,
        client.audio(),
      ).timeout(const Duration(seconds: 10));
      final chats = <Chat>[];
      for (final id in {for (final song in page.songs) song.chatId}) {
        final chat = await _unless(stopped, client.chat(id));
        if (chat != null) chats.add(chat);
      }
      final known = {for (final chat in chats) chat.id};
      await library.save([
        for (final song in page.songs)
          if (known.contains(song.chatId)) song,
      ], chats: chats);
    } catch (_) {
      // Not important, each chat is searched later.
    }
  }

  /// Adds new chats and says if there were any.
  Future<bool> _chats(Completer<void> stopped, {required bool needed}) async {
    final List<int>? all;
    try {
      all = await _ask(stopped, client.everyChat, tries: needed ? 4 : 1);
    } on Problem {
      if (needed) rethrow;
      return false;
    }
    if (all == null) return false;
    var some = false;
    _places = {for (final (i, id) in all.indexed) id: i};
    final known = await library.chatIds();
    final found = <Chat>[];
    for (final id in {...all}) {
      if (known.contains(id) || _secret.contains(id)) continue;
      try {
        final chat = await _unless(stopped, client.chat(id));
        chat == null ? _secret.add(id) : found.add(chat);
      } catch (_) {
        // The next run asks again.
      }
      if (stopped.isCompleted) return some;
      if (found.length == 100) {
        await library.save([], chats: found);
        found.clear();
        some = true;
      }
    }
    if (found.isEmpty) return some;
    await library.save([], chats: found);
    return true;
  }

  /// Goes through the posts of all chats since the last run.
  Future<void> _pages(Completer<void> stopped) async {
    var point = await library.point();
    if (point.started == 0) {
      point = (
        next: '',
        since: point.synced - _overlap,
        started: clock().millisecondsSinceEpoch ~/ 1000,
        synced: point.synced,
      );
    }
    final titles = await library.chatIds();
    final nameless = <int>{};
    var restarted = false;
    while (!stopped.isCompleted) {
      final AudioPage? page;
      try {
        page = await _ask(
          stopped,
          () => client.audio(offset: point.next, minDate: point.since),
        );
      } on Problem {
        // An old offset may have expired, so start this run again.
        if (point.next.isEmpty || restarted) rethrow;
        restarted = true;
        point = _at(point, '');
        continue;
      }
      if (page == null) return;
      final chats = <int, Chat>{};
      for (final id in {for (final song in page.songs) song.chatId}) {
        if (titles.contains(id) || nameless.contains(id)) continue;
        try {
          final chat = await _ask(
            stopped,
            () async => await client.chat(id) ?? Chat(id, ''),
            tries: 1,
          );
          if (chat == null) return;
          chats[id] = chat;
        } on Problem {
          nameless.add(id);
        }
      }
      final last = page.next.isEmpty;
      if (!last && page.next == point.next) {
        throw const Problem('Telegram repeats the same page.');
      }
      point = last
          ? (next: '', since: 0, started: 0, synced: point.started)
          : _at(point, page.next);
      await library.save(page.songs, chats: chats.values, point: point);
      titles.addAll(chats.keys);
      if (last) return;
      await _pause(_gap, stopped);
    }
  }

  /// Loads the kind and photo of chats that have none.
  Future<void> _details(Completer<void> stopped) async {
    for (final id in await library.withoutDetails()) {
      try {
        final chat = await _ask(
          stopped,
          () async => await client.chat(id) ?? Chat(id, ''),
          tries: 1,
        );
        if (chat == null) return;
        await library.describe(chat);
      } on Problem {
        // We may have left this chat.
      }
    }
  }

  /// Finds older songs, a page of each chat in turn. False when stopped.
  Future<bool> _histories(Completer<void> stopped) async {
    final refused = <int>{};
    while (true) {
      final chats = [
        for (final chat in await library.unfinished())
          if (!refused.contains(chat.id)) chat,
      ]..sort((a, b) => _place(a).compareTo(_place(b)));
      if (chats.isEmpty) return true;
      _turnTo = false;
      for (final (:id, :from) in chats) {
        if (stopped.isCompleted || _again) return false;
        if (_turnTo) break;
        final ChatAudioPage? page;
        try {
          page = await _ask(
            stopped,
            () => client.chatAudio(id, from: from),
            tries: 1,
          );
        } on Problem {
          // We may have left this chat.
          refused.add(id);
          continue;
        }
        if (page == null) return false;
        if (page.next == from && from != 0) refused.add(id);
        await library.save(
          page.songs,
          history: (
            chat: id,
            from: from,
            older: page.next == 0 ? null : page.next,
            total: page.total,
          ),
        );
        await _pause(_gap, stopped);
        if (id == _open) break;
      }
    }
  }

  /// Chats without a first page come before all others.
  int _place(({int id, int from}) chat) => chat.id == _open
      ? -1
      : (_places[chat.id] ?? _places.length) +
            (chat.from == 0 ? 0 : _places.length + 1);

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

  SyncPoint _at(SyncPoint point, String next) => (
    next: next,
    since: point.since,
    started: point.started,
    synced: point.synced,
  );

  Future<T> _unless<T>(Completer<void> stopped, Future<T> answer) => Future.any(
    [answer, stopped.future.then((_) => throw const Problem('Stopped.'))],
  );

  Future<void> _pause(Duration time, Completer<void> stopped) =>
      Future.any([sleep(time), stopped.future]);

  void _show(IndexStage stage, {DateTime? until}) {
    const busy = {IndexStage.running, IndexStage.waiting, IndexStage.retrying};
    status.value = !_first && busy.contains(stage)
        ? (stage: IndexStage.checking, until: null)
        : (stage: stage, until: until);
  }
}
