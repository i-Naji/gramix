import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/live_updates.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// The library of the signed-in account, kept up to date while online.
class LibrarySync {
  LibrarySync(
    this.library, {
    required this.busy,
    this.downloads,
    this.clock = DateTime.now,
  }) {
    library.damaged.addListener(
      () => _status.value = (stage: IndexStage.damaged, until: null),
    );
  }
  final Library library;

  /// Null in builds that can't save songs.
  final Downloads? downloads;

  /// True while a song needs the connection.
  final bool Function() busy;
  final DateTime Function() clock;

  ValueListenable<IndexStatus> get status => _status;
  final _status = ValueNotifier<IndexStatus>((
    stage: IndexStage.idle,
    until: null,
  ));

  TelegramClient? _client;
  Indexer? _indexer;
  LiveUpdates? _live;
  DateTime? _looked;

  /// Telegram does not repeat every update after a long break.
  static const _stale = Duration(minutes: 10);

  void start(TelegramClient client) {
    if (_client != null) return;
    _client = client;
    _indexer = Indexer(
      client,
      library,
      busy: () => busy() || _questions > 0 || clock().isBefore(_quiet),
      status: _status,
    );
    _live = LiveUpdates(
      client,
      library,
      onNewChat: look,
      onFolders: () => unawaited(findFolders()),
    )..start();
    downloads?.start(client);
    look();
  }

  int _questions = 0;
  DateTime _quiet = DateTime(0);

  /// Pauses the indexer for a moment, while you type or scroll.
  void hold() => _quiet = clock().add(const Duration(seconds: 2));

  /// Runs a request before the indexer goes on.
  Future<T> first<T>(Future<T> Function() ask) async {
    _questions++;
    try {
      return await ask();
    } finally {
      _questions--;
      hold();
    }
  }

  /// Call it when the connection comes back.
  void online() {
    downloads?.retry();
    final last = _looked;
    if (last == null ||
        _status.value.stage == IndexStage.failed ||
        clock().difference(last).abs() > _stale) {
      look();
    } else if (_notFound || _finding != null) {
      unawaited(findFolders());
    }
  }

  void look() {
    final indexer = _indexer;
    if (indexer == null || library.damaged.value) return;
    _looked = clock();
    unawaited(indexer.run());
    unawaited(findFolders());
  }

  Future<void> keepAll(int chat, bool on) async {
    await library.keepAll(chat, on);
    look();
  }

  /// Adds a chat you just joined.
  Future<void> joined(Chat chat) async {
    await library.save([], chats: [chat]);
    look();
  }

  Future<void>? _finding;
  bool _findAgain = false, _notFound = false;

  /// Loads the archive and the folders. The old ones stay if it fails.
  Future<void> findFolders() {
    _findAgain = _finding != null;
    return _finding ??= _findFolders().whenComplete(() => _finding = null);
  }

  Future<void> _findFolders() async {
    do {
      _findAgain = false;
      final client = _client;
      if (client == null) return;
      _notFound = false;
      // The next connection asks again.
      try {
        final archived = await client.archivedChats();
        if (_client == client) await library.saveArchive(archived);
      } catch (_) {
        _notFound = true;
      }
      try {
        final folders = client.folders;
        if (folders == null) continue;
        final found = [
          for (final (:id, :name) in folders)
            (id: id, name: name, chats: await client.folderChats(id)),
        ];
        if (_client == client) await library.saveFolders(found);
      } catch (_) {
        _notFound = true;
      }
    } while (_findAgain);
  }

  final _freshened = <int, DateTime>{};

  /// Loads the newest posts of a chat, for their views and reactions.
  Future<void> freshen(int chat) async {
    final client = _client, last = _freshened[chat];
    if (client == null) return;
    _indexer?.prefer(chat);
    if (last != null && clock().difference(last).abs() < _stale) return;
    _freshened[chat] = clock();
    try {
      // A song that is loading goes first.
      for (var i = 0; i < 40 && busy(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (_client != client) throw const Problem('We went offline.');
      final page = await first(() => client.chatAudio(chat));
      if (_client != client) return;
      if ((await library.depthNow(chat))?.from == 0) {
        await library.save(
          page.songs,
          history: (
            chat: chat,
            from: 0,
            older: page.next == 0 ? null : page.next,
            total: page.total,
          ),
        );
      } else {
        await library.save(page.songs);
        if (page.total case final songs?) await library.setTotal(chat, songs);
      }
    } catch (_) {
      _freshened.remove(chat);
    }
  }

  void leave(int chat) => _indexer?.release(chat);

  /// Drops the client. The songs stay.
  Future<void> detach() async {
    final live = _live;
    final indexer = _indexer;
    _client = null;
    _live = null;
    _indexer = null;
    downloads?.stop();
    await live?.stop();
    await indexer?.stop();
  }

  Future<void> close() async {
    await detach();
    await downloads?.close();
    await library.close();
  }
}
