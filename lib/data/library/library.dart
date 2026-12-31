import 'dart:convert';
import 'dart:math';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, compute, listEquals, setEquals;
import 'package:gramix/data/library/calm.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// How far the indexer got. See [SyncState].
typedef SyncPoint = ({String next, int since, int started, int synced});

/// A chat with music in it. [fresh] counts the songs since a given time.
typedef ChatSongs = ({
  Chat chat,
  int songs,
  int fresh,
  Duration length,
  Song latest,
  bool keepAll,
});

/// How much of a chat is stored. Songs before message [from] are missing.
typedef ChatDepth = ({int? from, int kept, int? total, bool keepAll});

/// Where the search for older songs goes on. Done when [older] is null.
typedef HistoryPoint = ({int chat, int from, int? older, int? total});

/// [words] has every spelling of the name, one in each line.
typedef ArtistSongs = ({String name, int songs, String words});

typedef Playlist = ({int id, String name, int songs, List<Song> covers});

/// A chat folder, or the archive.
typedef ChatFolder = ({int id, String name, Set<int> chats});

/// The [ChatFolder.id] of the archive. Telegram counts folders from 2.
const archive = 1;

enum Smart { mostPlayed, forgotten, popular }

/// [mine] is the order of a playlist, or the last added first.
enum SongOrder {
  mine,
  newest,
  oldest,
  views,
  reactions,
  plays,
  title,
  artist,
  length,
}

/// Which songs a list is about.
class Within {
  const Within({
    this.chat,
    this.liked = false,
    this.saved = false,
    this.artist,
    this.playlist,
    this.folder,
    this.smart,
    this.atLeast,
    this.atMost,
    this.since,
  });
  final int? chat, playlist, folder;

  /// In seconds.
  final int? atLeast, atMost;

  /// In Unix seconds.
  final int? since;
  final Smart? smart;

  final bool liked, saved;
  final String? artist;

  /// Lists the user fills by hand.
  bool get isMine => liked || saved || playlist != null;

  /// Whether songs from archived chats are included.
  bool get _hasAll =>
      isMine || smart == Smart.mostPlayed || smart == Smart.forgotten;

  SongOrder get order => switch (smart) {
    _ when isMine => SongOrder.mine,
    Smart.mostPlayed || Smart.forgotten => SongOrder.plays,
    Smart.popular => SongOrder.views,
    null => SongOrder.newest,
  };
}

typedef SavedFile = ({String name, String? cover, int? size});

enum SaveState { waiting, done, failed }

typedef Totals = ({int songs, Duration length});

class Library {
  Library(this.db, {this.perChat = keptPerChat, this.room = 100000});
  final LibraryDb db;

  /// How many songs of a chat are stored.
  final int perChat;

  /// Above this many songs, chats only get their first ones.
  final int room;

  /// The database file is broken.
  ValueListenable<bool> get damaged => _damaged;
  final _damaged = ValueNotifier(false);

  void failed(Object error) {
    if (isDamage(error)) _damaged.value = true;
  }

  /// Posts deleted since the start. A late page may still hold them.
  final _gone = <(int, int)>{};

  static const SyncPoint start = (next: '', since: 0, started: 0, synced: 0);

  /// Adds or updates [songs], and saves [point] in the same transaction.
  Future<void> save(
    List<Song> songs, {
    Iterable<Chat> chats = const [],
    SyncPoint? point,
    HistoryPoint? history,
    bool whole = false,
    bool back = false,
  }) => db.transaction(() async {
    if (back) {
      _gone.removeAll([for (final s in songs) (s.chatId, s.messageId)]);
    } else if (_gone.isNotEmpty) {
      songs = [
        for (final s in songs)
          if (!_gone.contains((s.chatId, s.messageId))) s,
      ];
    }
    final here = await _rows(songs);
    int? total;
    if (history != null) {
      final row = await _chatRow(history.chat);
      if (row == null || row.older != history.from) return;
      total = history.total ?? row.total ?? 0;
    } else {
      songs = await _within(songs, here);
    }
    final now = {for (final s in songs) (s.chatId, s.messageId): s.uniqueId};
    // A post can get another song.
    final old = [
      for (final row in here)
        if (now[(row.chat, row.message)] case final file?
            when file != row.uniqueId)
          row,
    ];
    final files = {...now.values, for (final row in old) row.uniqueId};
    await db.batch((batch) {
      for (final chat in chats) {
        batch.insert(
          db.chats,
          ChatsCompanion.insert(
            id: Value(chat.id),
            title: chat.title,
            kind: Value(chat.kind),
            photo: Value(chat.photo),
            older: Value(whole ? null : 0),
          ),
          onConflict: DoUpdate<$ChatsTable, ChatRow>(
            (old) => ChatsCompanion.custom(
              title: Variable(chat.title),
              kind: Variable(chat.kind.index),
              photo: Variable(chat.photo),
              older: CaseWhenExpression(
                cases: [
                  CaseWhen(
                    old.older.equals(_stranger),
                    then: Variable<int>(whole ? null : 0),
                  ),
                ],
                orElse: old.older,
              ),
            ),
          ),
        );
      }
      batch.insertAllOnConflictUpdate(db.songs, [
        for (final song in songs) _row(song),
      ]);
    });
    await _keepSaved(old);
    await _relist(files);
    if (old.isNotEmpty) await _dropLost();
    if (history != null) {
      await (db.update(
        db.chats,
      )..where((c) => c.id.equals(history.chat))).write(
        ChatsCompanion(older: Value(history.older), total: Value(total)),
      );
    }
    if (point != null) {
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              id: const Value(0),
              next: Value(point.next),
              since: Value(point.since),
              started: Value(point.started),
              synced: Value(point.synced),
            ),
          );
    }
  });

  Future<ChatRow?> _chatRow(int id) =>
      (db.select(db.chats)..where((c) => c.id.equals(id))).getSingleOrNull();

  /// Leaves out songs that are older than what we keep of their chat.
  Future<List<Song>> _within(List<Song> songs, List<SongRow> here) async {
    if (songs.isEmpty) return songs;
    final find = db.select(db.chats)
      ..where(
        (c) =>
            c.id.isIn({for (final s in songs) s.chatId}) &
            c.older.isBiggerThanValue(0),
      );
    final from = {for (final c in await find.get()) c.id: c.older!};
    if (from.isEmpty) return songs;
    final had = {for (final row in here) (row.chat, row.message)};
    return [
      for (final s in songs)
        if (s.messageId >= (from[s.chatId] ?? 0) ||
            had.contains((s.chatId, s.messageId)))
          s,
    ];
  }

  /// Null for a chat that isn't one of yours.
  Stream<ChatDepth?> depth(int chat) => steady(
    _changesOf([db.chats, db.songs]),
    () => depthNow(chat),
    same: (a, b) => a == b,
    rest: (_) => const Duration(milliseconds: 500),
  );

  Future<ChatDepth?> depthNow(int chat) async {
    final row = await db
        .customSelect(
          'SELECT older, total, keep_all, '
          '(SELECT COUNT(*) FROM songs WHERE chat = c.id) AS kept '
          'FROM chats c WHERE id = ? AND older IS NOT $_stranger',
          variables: [Variable(chat)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final from = row.readNullable<int>('older');
    final kept = row.read<int>('kept');
    return (
      from: from,
      kept: kept,
      total: from == null
          ? kept
          : switch (row.readNullable<int>('total')) {
              null || 0 => null,
              final all => max(kept, all),
            },
      keepAll: row.read<bool>('keep_all'),
    );
  }

  /// Saves how many songs Telegram counts in a chat.
  Future<void> setTotal(int chat, int songs) =>
      (db.update(db.chats)..where((c) => c.id.equals(chat))).write(
        ChatsCompanion(total: Value(songs)),
      );

  /// Whether all songs of a chat are stored.
  Future<void> keepAll(int chat, bool on) => (db.update(
    db.chats,
  )..where((c) => c.id.equals(chat))).write(ChatsCompanion(keepAll: Value(on)));

  /// Removes old songs of chats that are far over [perChat], in steps.
  Future<void> trim({int step = 2000}) async {
    final find = db.select(db.chats)
      ..where(
        (c) =>
            c.keepAll.not() &
            // Not indexed yet, so the order isn't known.
            (c.older.isNull() | c.older.isBiggerThanValue(0)),
      );
    for (final chat in [for (final c in await find.get()) c.id]) {
      while (await _trim(chat, step)) {}
    }
  }

  /// False when nothing is left to do.
  Future<bool> _trim(int chat, int step) => db.transaction(() async {
    final row = await _chatRow(chat);
    if (row == null || row.keepAll || row.older == 0) return false;
    Future<int?> at(int place) async {
      final found = await db
          .customSelect(
            'SELECT message FROM songs WHERE chat = $chat AND message >= '
            '${row.older ?? 1} ORDER BY message DESC LIMIT 1 OFFSET $place',
          )
          .getSingleOrNull();
      return found?.read<int>('message');
    }

    var from = row.older;
    if (await at(perChat + perChat ~/ 10) != null) {
      from = await at(perChat - 1);
      final kept = db.songs.message.count();
      final count = db.selectOnly(db.songs)
        ..addColumns([kept])
        ..where(db.songs.chat.equals(chat));
      final all = row.older == null
          ? (await count.getSingle()).read(kept)
          : row.total;
      await (db.update(db.chats)..where((c) => c.id.equals(chat))).write(
        ChatsCompanion(older: Value(from), total: Value(all)),
      );
    }
    if (from == null) return false;
    final old = await db
        .customSelect(
          'SELECT message, unique_id FROM songs WHERE chat = $chat '
          'AND message > 0 AND message < $from '
          'AND unique_id NOT IN ($filesInUse) LIMIT $step',
        )
        .get();
    if (old.isEmpty) return false;
    await db.customUpdate(
      'DELETE FROM songs WHERE chat = $chat AND message IN '
      '(${old.map((r) => r.read<int>('message')).join(', ')})',
      updates: {db.songs},
      updateKind: UpdateKind.delete,
    );
    await _relist({for (final row in old) row.read<String>('unique_id')});
    return old.length == step;
  });

  /// Used in [Chats.older] for a chat you are not in.
  static const _stranger = -1;

  /// Chats found on Telegram since the start.
  final _met = <int, Chat>{};
  void meet(Chat chat) => _met[chat.id] = chat;
  Chat? met(int id) => _met[id];

  Future<Chat?> chat(int id) async {
    final row = await (db.select(
      db.chats,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    return row == null ? null : _chat(row);
  }

  Future<bool> isStranger(int chat) async =>
      (await _chatRow(chat))?.older == _stranger;

  /// Every post with a song that is liked or in a playlist, newest first.
  Future<List<Song>> songsInUse() async {
    final find = db.select(db.songs)
      ..where(
        (_) => const CustomExpression<bool>(
          'unique_id IN (SELECT file FROM likes '
          'UNION SELECT file FROM playlist_songs)',
        ),
      )
      // Saved songs whose post is gone have a negative id.
      ..orderBy([
        (s) => OrderingTerm.desc(s.message.isBiggerThanValue(0)),
        (s) => OrderingTerm.desc(s.date),
      ]);
    return [for (final row in await find.get()) _song(row)];
  }

  Future<void> describe(Chat chat) =>
      (db.update(db.chats)..where((c) => c.id.equals(chat.id))).write(
        ChatsCompanion(
          title: Value(chat.title),
          kind: Value(chat.kind),
          photo: Value(chat.photo),
        ),
      );

  /// Makes sure a liked song is stored with this very post.
  Future<void> keep(Song song) => db.transaction(() async {
    final file = song.uniqueId, from = song.chatId;
    if (file.isEmpty || from == 0) return;
    final find = db.select(db.songs)..where((s) => s.uniqueId.equals(file));
    final here = await find.get();
    if (here.any((s) => s.chat == from && s.message == song.messageId)) return;
    final taken =
        song.messageId <= 0 ||
        (await _rowsOf(from, [song.messageId])).isNotEmpty;
    if (taken && here.isNotEmpty) return;
    final chat = _met[from] ?? Chat(from, '');
    await db
        .into(db.chats)
        .insert(
          ChatsCompanion.insert(
            id: Value(from),
            title: chat.title,
            kind: Value(chat.kind),
            photo: Value(chat.photo),
            older: const Value(_stranger),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    var row = _row(song);
    // The id may belong to another song by now.
    if (taken) {
      row = row.copyWith(message: Value(await _freeNumber(from)));
    }
    await db.into(db.songs).insertOnConflictUpdate(row);
    await _relist({file});
  });

  /// Removes songs of strangers that are no longer used.
  Future<void> _tidy() => db.transaction(() async {
    const unwanted =
        'chat IN (SELECT id FROM chats WHERE older = $_stranger) '
        'AND $_unused';
    final files = await db
        .customSelect('SELECT DISTINCT unique_id FROM songs WHERE $unwanted')
        .map((row) => row.read<String>('unique_id'))
        .get();
    if (files.isEmpty) return;
    await db.customUpdate(
      'DELETE FROM songs WHERE $unwanted',
      updates: {db.songs},
      updateKind: UpdateKind.delete,
    );
    await _relist({...files});
  });

  static const _unused =
      'unique_id NOT IN (SELECT file FROM likes) '
      'AND unique_id NOT IN (SELECT file FROM playlist_songs) '
      'AND unique_id NOT IN (SELECT file FROM downloads)';

  /// A free negative id. Telegram never uses those.
  Future<int> _freeNumber(int chat) async {
    final lowest = db.songs.message.min();
    final find = db.selectOnly(db.songs)
      ..addColumns([lowest])
      ..where(db.songs.chat.equals(chat));
    return min(0, (await find.getSingle()).read(lowest) ?? 0) - 1;
  }

  Stream<Fame> fame(Song song) =>
      (db.select(db.songs)..where(
            (s) =>
                s.chat.equals(song.chatId) &
                s.message.equals(song.messageId) &
                (song.messageId > 0
                    ? const Constant(true)
                    : s.uniqueId.equals(song.uniqueId)),
          ))
          .watchSingleOrNull()
          .map((row) => row == null ? song.fame : _song(row).fame)
          .distinct();

  /// Updates the views and reactions of a post.
  Future<void> setFame(int chatId, int messageId, Fame fame) =>
      (db.update(db.songs)
            ..where((s) => s.chat.equals(chatId) & s.message.equals(messageId)))
          .write(
            SongsCompanion(
              views: Value(fame.views),
              reactions: Value(fame.reactions),
              emoji: Value(fame.emoji),
            ),
          );

  Future<void> remove(int chatId, List<int> messageIds) => db.transaction(
    () async {
      messageIds = [
        for (final id in messageIds)
          if (id > 0) id,
      ];
      _gone.addAll([for (final id in messageIds) (chatId, id)]);
      final old = await _rowsOf(chatId, messageIds);
      if (old.isEmpty) return;
      await (db.delete(
        db.songs,
      )..where((s) => s.chat.equals(chatId) & s.message.isIn(messageIds))).go();
      await _keepSaved(old);
      await _relist({for (final row in old) row.uniqueId});
      await _dropLost();
    },
  );

  /// Keeps a saved song when its last post is gone.
  Future<void> _keepSaved(List<SongRow> gone) async {
    final last = {for (final row in gone) row.uniqueId: row};
    for (final MapEntry(key: file, value: row) in last.entries) {
      final saved = await (db.select(
        db.downloads,
      )..where((d) => d.file.equals(file))).getSingleOrNull();
      if (saved?.name == null) continue;
      final other = db.select(db.songs)
        ..where((s) => s.uniqueId.equals(file))
        ..limit(1);
      if (await other.getSingleOrNull() != null) continue;
      final free = await _freeNumber(row.chat);
      await db.into(db.songs).insert(row.copyWith(message: free));
    }
  }

  /// Removes downloads that can't be loaded any more.
  Future<void> _dropLost() async {
    await (db.delete(db.downloads)..where(
          (d) =>
              d.name.isNull() &
              notExistsQuery(
                db.select(db.songs)..where((s) => s.uniqueId.equalsExp(d.file)),
              ),
        ))
        .go();
  }

  /// What a download of a whole list would add.
  Future<({List<String> files, int size})> notSaved({
    String query = '',
    Within within = const Within(),
  }) async {
    final find = db.selectOnly(db.songs, distinct: true)
      ..addColumns([db.songs.uniqueId, db.songs.size])
      ..where(
        _matches(db.songs, query, within) &
            db.songs.uniqueId.equals('').not() &
            notExistsQuery(
              db.select(db.downloads)..where(
                (d) => d.file.equalsExp(db.songs.uniqueId) & d.problem.isNull(),
              ),
            ),
      );
    final rows = await find.get();
    return (
      files: [for (final row in rows) row.read(db.songs.uniqueId)!],
      size: rows.fold(0, (sum, row) => sum + row.read(db.songs.size)!),
    );
  }

  /// Adds songs to the downloads that may not be stored yet.
  Future<void> wantToSave(List<Song> songs) => db.transaction(() async {
    for (final song in songs) {
      await keep(song);
    }
    await wantSaved([for (final song in songs) song.uniqueId]);
  });

  Future<void> wantSaved(Iterable<String> files) => db.transaction(() async {
    await db.batch(
      (batch) => batch.insertAll(
        db.downloads,
        [
          for (final file in files)
            if (file.isNotEmpty)
              DownloadsCompanion.insert(file: file, at: _now),
        ],
        onConflict: DoUpdate(
          (_) => const DownloadsCompanion(problem: Value(null)),
        ),
      ),
    );
    await _dropLost();
  });

  /// The song that has waited longest and is not in [except].
  Future<Song?> nextToSave(Set<String> except) async {
    final find =
        // CROSS JOIN makes SQLite read the few files first.
        db.select(db.downloads).join([crossJoin(db.songs)])
          ..where(
            db.downloads.file.equalsExp(db.songs.uniqueId) &
                _newest('songs') &
                db.downloads.name.isNull() &
                db.downloads.problem.isNull() &
                db.downloads.file.isNotIn(except),
          )
          ..orderBy([
            OrderingTerm.asc(db.downloads.at),
            OrderingTerm.desc(db.songs.date),
          ])
          ..limit(1);
    final row = await find.getSingleOrNull();
    return row == null ? null : _song(row.readTable(db.songs));
  }

  Future<Song?> songOf(String file) async {
    final find = db.select(db.songs)
      ..where((s) => s.uniqueId.equals(file) & _newest('songs'))
      ..limit(1);
    final row = await find.getSingleOrNull();
    return row == null ? null : _song(row);
  }

  Future<bool> wantsSaved(String file) async =>
      await (db.select(
        db.downloads,
      )..where((d) => d.file.equals(file))).getSingleOrNull() !=
      null;

  /// Whether a song is on the list, and neither saved nor refused yet.
  Future<bool> waitsToSave(String file) async =>
      await (db.select(db.downloads)..where(
            (d) => d.file.equals(file) & d.name.isNull() & d.problem.isNull(),
          ))
          .getSingleOrNull() !=
      null;

  Future<bool> savedCover(String file, SavedFile to) async =>
      await (db.update(db.downloads)
            ..where((d) => d.file.equals(file) & d.name.equals(to.name)))
          .write(DownloadsCompanion(cover: Value(to.cover))) >
      0;

  /// False if it was removed in the meantime.
  Future<bool> saved(
    String file, {
    required String name,
    String? cover,
    int? size,
  }) => _change(
    file,
    DownloadsCompanion(
      name: Value(name),
      cover: Value(cover),
      size: Value(size),
    ),
  );
  Future<void> saveFailed(String file, String why) =>
      _change(file, DownloadsCompanion(problem: Value(why)));
  Future<void> saveAgain(String file) => _change(
    file,
    const DownloadsCompanion(
      name: Value(null),
      cover: Value(null),
      size: Value(null),
    ),
  );
  Future<bool> _change(String file, DownloadsCompanion to) async =>
      await (db.update(
        db.downloads,
      )..where((d) => d.file.equals(file))).write(to) >
      0;

  Future<void> unsave(Iterable<String> files) => db.transaction(() async {
    for (final some in _parts(files.toSet())) {
      await (db.delete(db.downloads)..where((d) => d.file.isIn(some))).go();
      await (db.delete(db.songs)..where(
            (s) =>
                s.uniqueId.isIn(some) &
                s.message.isSmallerThanValue(0) &
                const CustomExpression<bool>('($_unused)'),
          ))
          .go();
    }
    await _tidy();
    await _relist({...files});
  });

  Future<Map<String, SavedFile>> savedFiles() async => {
    for (final row in await db.select(db.downloads).get())
      if (row.name case final name?)
        row.file: (name: name, cover: row.cover, size: row.size),
  };

  /// Every song to keep, by [Song.uniqueId].
  Stream<Map<String, SaveState>> saves() => db
      .select(db.downloads)
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.file: row.name != null
                ? SaveState.done
                : row.problem != null
                ? SaveState.failed
                : SaveState.waiting,
        },
      );

  Future<String?> saveProblem(String file) async => (await (db.select(
    db.downloads,
  )..where((d) => d.file.equals(file))).getSingleOrNull())?.problem;

  /// The size of all saved songs, in bytes.
  Stream<int> savedSize() => db
      .customSelect(
        'SELECT COALESCE(SUM(s.size), 0) AS size FROM downloads d '
        'CROSS JOIN songs s ON s.unique_id = d.file '
        'WHERE ${_isNewest('s')} AND d.name IS NOT NULL',
        readsFrom: {db.songs, db.downloads},
      )
      .watchSingle()
      .map((row) => row.read<int>('size'));

  /// Songs after [after], or before it when [backwards].
  Future<List<Song>> page({
    String query = '',
    Within within = const Within(),
    Song? after,
    int limit = 100,
    bool shuffled = false,
    SongOrder order = SongOrder.newest,
    bool backwards = false,
    int? from,
  }) async {
    final keys = [
      for (final (key, isText) in _order(order, within).$1)
        isText
            ? CustomExpression<String>(key('songs'))
            : CustomExpression<int>(key('songs')),
    ];
    Future<List<TypedResult>> ask({bool? listed}) => _find(
      query: query,
      within: within,
      after: after,
      limit: limit,
      shuffled: shuffled,
      order: order,
      backwards: backwards,
      listed: listed,
      from: from,
    ).addColumns(keys).get();
    final List<TypedResult> rows;
    if (keys.isEmpty && !shuffled && await _isBig(within.folder)) {
      // Two queries, because the index is split by listed.
      final both = await Future.wait([ask(listed: true), ask(listed: false)]);
      final sign = (order == SongOrder.oldest) != backwards ? 1 : -1;
      final had = <(int, int)>{};
      final merged = [
        for (final part in both)
          for (final row in part)
            // A song can move from one part to the other between the two.
            if (row.readTable(db.songs) case final song
                when had.add((song.chat, song.message)))
              (row, song),
      ]..sort((a, b) => sign * _byDate(a.$2, b.$2));
      rows = [for (final (row, _) in merged.take(limit)) row];
    } else {
      rows = await ask();
    }
    return [
      for (final row in rows)
        if (_song(row.readTable(db.songs)) case final song)
          _placed(song, order, within, [
            for (final key in keys) row.read<Object>(key),
          ]),
    ];
  }

  /// Whether reading a folder by date is faster than by chat.
  Future<bool> _isBig(int? folder) async {
    if (folder == null) return false;
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS songs FROM (SELECT 1 FROM songs WHERE chat IN '
          '(SELECT chat FROM folder_chats WHERE folder = $folder) LIMIT 5000)',
        )
        .getSingle();
    return row.read<int>('songs') == 5000;
  }

  static int _byDate(SongRow a, SongRow b) {
    if (a.date != b.date) return a.date.compareTo(b.date);
    if (a.chat != b.chat) return a.chat.compareTo(b.chat);
    return a.message.compareTo(b.message);
  }

  /// Where a song was in its list, for the next page.
  static final _places = Expando<(SongOrder, String, List<Object?>)>();

  /// The place of a song as JSON, for the saved queue.
  static Json? placeOf(Song song) => switch (_places[song]) {
    (final order, final list, final at) => {
      'order': order.name,
      'list': list,
      'at': at,
    },
    _ => null,
  };

  static void putBack(Song song, Object? place) {
    if (place case {
      'order': final String name,
      'list': final String list,
      'at': final List<Object?> at,
    } when at.every((v) => v == null || v is num || v is String)) {
      final order = SongOrder.values.asNameMap()[name];
      if (order == null) return;
      _places[song] = (order, list, at);
    }
  }

  Song _placed(Song song, SongOrder order, Within within, List<Object?> at) {
    _places[song] = (order, _list(within), at);
    return song;
  }

  String _list(Within within) =>
      '${within.playlist} ${within.liked} ${within.saved}';

  Stream<List<Song>> newest(int limit) => _find(
    limit: limit,
  ).watch().map((rows) => [for (final row in rows) _song(row)]);

  SimpleSelectStatement<$SongsTable, SongRow> _find({
    String query = '',
    Within within = const Within(),
    Song? after,
    required int limit,
    bool shuffled = false,
    SongOrder order = SongOrder.newest,
    bool backwards = false,
    bool? listed,
    int? from,
  }) {
    final (keys, up) = _order(order, within);
    final rising = up != backwards;
    final mode = rising ? OrderingMode.asc : OrderingMode.desc;
    final find = db.select(db.songs)
      ..where((s) => _matches(s, query, within, listed: listed))
      ..orderBy([
        if (shuffled) (_) => OrderingTerm.random(),
        for (final (key, _) in keys)
          (_) => OrderingTerm(
            expression: CustomExpression<Object>(key('songs')),
            mode: mode,
          ),
        (s) => OrderingTerm(expression: s.date, mode: mode),
        (s) => OrderingTerm(expression: s.chat, mode: mode),
        (s) => OrderingTerm(expression: s.message, mode: mode),
      ])
      ..limit(limit);
    if (from != null) {
      find.where((s) => s.message.isBiggerOrEqualValue(from));
    }
    if (after == null) return find;
    final sign = rising ? '>' : '<';
    final here = '${after.date}, ${after.chatId}, ${after.messageId}';
    final known = switch (_places[after]) {
      (final by, final list, final at)
          when by == order && list == _list(within) =>
        at,
      _ => null,
    };
    return find..where(
      (_) => CustomExpression<bool>(
        [
          '(',
          for (final (key, _) in keys) '${key('songs')}, ',
          'songs.date, songs.chat, songs.message) $sign ',
          if (known != null || keys.isEmpty) ...[
            '(',
            for (final value in known ?? const <Object?>[])
              '${_literal(value)}, ',
            '$here)',
          ] else ...[
            '(SELECT ',
            for (final (key, _) in keys) '${key('here')}, ',
            '$here FROM songs here WHERE here.chat = ${after.chatId} '
                'AND here.message = ${after.messageId})',
          ],
        ].join(),
      ),
    );
  }

  String _literal(Object? value) => switch (value) {
    final String text => "'${text.replaceAll("'", "''")}'",
    _ => '$value',
  };

  /// The columns to sort by before the date, and which of them are text.
  (List<(String Function(String table), bool)>, bool) _order(
    SongOrder order,
    Within within,
  ) => switch (order) {
    SongOrder.mine when within.playlist != null => (
      [
        (
          (t) =>
              '(SELECT i.position FROM playlist_songs i '
              'WHERE i.playlist = ${within.playlist} '
              'AND i.file = $t.unique_id)',
          false,
        ),
      ],
      true,
    ),
    SongOrder.mine when within.liked => (
      [
        (
          (t) => '(SELECT l.date FROM likes l WHERE l.file = $t.unique_id)',
          false,
        ),
      ],
      false,
    ),
    SongOrder.mine when within.saved => (
      [
        (
          (t) => '(SELECT d.at FROM downloads d WHERE d.file = $t.unique_id)',
          false,
        ),
      ],
      false,
    ),
    SongOrder.mine || SongOrder.newest => (const [], false),
    SongOrder.oldest => (const [], true),
    SongOrder.views => ([((t) => '$t.views', false)], false),
    SongOrder.reactions => ([((t) => '$t.reactions', false)], false),
    SongOrder.plays => (
      [
        (
          (t) => '(SELECT COUNT(*) FROM listens p WHERE p.file = $t.unique_id)',
          false,
        ),
      ],
      false,
    ),
    SongOrder.title => ([((t) => '$t.words', true)], true),
    SongOrder.artist => (
      [
        ((t) => "($t.who = '')", false),
        ((t) => '$t.who', true),
        ((t) => '$t.words', true),
      ],
      true,
    ),
    SongOrder.length => ([((t) => '$t.duration', false)], false),
  };

  /// How many songs all chats have, and how many chats are still open.
  Stream<({int songs, int open, int chats})> everywhere() => steady(
    _changesOf([db.chats, db.songs]),
    () async {
      final row = await db
          .customSelect(
            'SELECT COUNT(*) AS chats, COALESCE(SUM(older = 0), 0) AS open, '
            'COALESCE(SUM(MAX(COALESCE(total, 0), (SELECT COUNT(*) FROM songs '
            'WHERE chat = c.id AND message > 0))), 0) AS songs '
            'FROM chats c WHERE older IS NOT $_stranger',
          )
          .getSingle();
      return (
        songs: row.read<int>('songs'),
        open: row.read<int>('open'),
        chats: row.read<int>('chats'),
      );
    },
    same: (a, b) => a == b,
    rest: (_) => const Duration(seconds: 3),
  );

  Stream<int> count({String query = '', Within within = const Within()}) =>
      totals(query: query, within: within).map((t) => t.songs).distinct();

  Stream<Totals> totals({String query = '', Within within = const Within()}) {
    final number = countAll();
    final seconds = db.songs.duration.sum();
    final find = db.selectOnly(db.songs)
      ..addColumns([number, seconds])
      ..where(_matches(db.songs, query, within));
    return steady(
      _changesOf([
        db.songs,
        if (within.folder != null) db.folderChats,
        if (within.liked) db.likes,
        if (within.saved) db.downloads,
        if (within.playlist != null) db.playlistSongs,
        if (within.smart != null) ...[db.listens, db.likes, db.plays],
      ]),
      () async {
        final row = await find.getSingle();
        return (
          songs: row.read(number)!,
          length: Duration(seconds: row.read(seconds) ?? 0),
        );
      },
      same: (a, b) => a == b,
      rest: (now) =>
          now.songs > 20000 ? const Duration(seconds: 1) : Duration.zero,
    );
  }

  Stream<void> _changesOf(List<TableInfo> tables) =>
      db.tableUpdates(TableUpdateQuery.onAllTables(tables));

  /// Chats with music, the one with the newest song first.
  Stream<List<ChatSongs>> chats({int since = 0}) => steady(
    _changesOf([db.songs, db.chats]),
    () async {
      final rows = await db
          .customSelect(
            // With a single MAX, SQLite takes the other columns from that row.
            'SELECT c.id AS chat_id, c.title AS chat_title, c.kind, c.photo, '
            'c.keep_all, '
            'CASE WHEN c.older IS NULL THEN n.songs '
            'ELSE MAX(n.songs, COALESCE(c.total, 0)) END AS songs, n.seconds, n.fresh, s.* '
            'FROM (SELECT chat, message, COUNT(*) AS songs, '
            'SUM(duration) AS seconds, SUM(date > ?) AS fresh, '
            'MAX(date) AS latest FROM songs GROUP BY chat) n '
            'JOIN chats c ON c.id = n.chat '
            'JOIN songs s ON s.chat = n.chat AND s.message = n.message '
            'WHERE c.older IS NOT $_stranger '
            'ORDER BY n.latest DESC, n.chat',
            variables: [Variable(since)],
          )
          .get();
      return [
        for (final row in rows)
          (
            chat: Chat(
              row.read<int>('chat_id'),
              row.read<String>('chat_title'),
              kind: ChatKind.values[row.read<int>('kind')],
              photo: row.readNullable<Uint8List>('photo'),
            ),
            songs: row.read<int>('songs'),
            fresh: row.read<int>('fresh'),
            length: Duration(seconds: row.read<int>('seconds')),
            latest: _song(db.songs.map(row.data)),
            keepAll: row.read<bool>('keep_all'),
          ),
      ];
    },
    same: (a, b) => alike(
      a,
      b,
      (a, b) =>
          a.songs == b.songs &&
          a.fresh == b.fresh &&
          a.length == b.length &&
          a.keepAll == b.keepAll &&
          sameChat(a.chat, b.chat) &&
          sameSong(a.latest, b.latest),
    ),
    rest: (all) => Duration(
      milliseconds: all.fold(0, (sum, c) => sum + c.songs) > 100000
          ? 2000
          : 400,
    ),
  );

  /// Artists by name, built on another isolate.
  Stream<List<ArtistSongs>> artists() => steady(
    _changesOf([db.songs]),
    () async {
      final row = await db
          .customSelect(
            'SELECT json_group_array(json_array(artist, who, songs)) AS found '
            'FROM (SELECT artist, who, COUNT(*) AS songs '
            'FROM songs INDEXED BY songs_artists '
            "WHERE listed = 1 AND who <> '' GROUP BY artist, who)",
          )
          .getSingle();
      final found = row.read<String>('found');
      return found.length < 50000
          ? _artistsFrom(found)
          : compute(_artistsFrom, found);
    },
    same: listEquals,
    rest: (all) => Duration(milliseconds: all.length > 5000 ? 10000 : 1500),
  );

  static List<ArtistSongs> _artistsFrom(String found) {
    final all = <String, Map<String, int>>{};
    for (final each in jsonDecode(found) as List) {
      if (each case [final String artist, final String who, final int songs]) {
        final names = all[who] ??= {};
        final name = withoutChannel(artist);
        names[name] = (names[name] ?? 0) + songs;
      }
    }
    final artists = <ArtistSongs>[];
    for (final MapEntry(key: who, value: names) in all.entries) {
      var name = names.keys.first, songs = 0;
      for (final MapEntry(:key, :value) in names.entries) {
        songs += value;
        if (value > names[name]!) name = key;
      }
      final spellings = {
        words(name),
        if (names.length > 1) ...names.keys.map(words),
        who,
      };
      artists.add((name: name, songs: songs, words: spellings.join('\n')));
    }
    return artists..sort((a, b) => a.words.compareTo(b.words));
  }

  /// The song that gives an artist a picture.
  Future<Song?> newestOf(String artist) async =>
      (await page(within: Within(artist: artist), limit: 1)).firstOrNull;

  /// The chats a song was posted in, with the newest post of each.
  Future<List<({Chat chat, Song song})>> copies(String file) async {
    if (file.isEmpty) return const [];
    final find =
        db.select(db.songs).join([
            innerJoin(db.chats, db.chats.id.equalsExp(db.songs.chat)),
          ])
          ..where(db.songs.uniqueId.equals(file))
          ..orderBy([
            OrderingTerm.desc(db.songs.date),
            OrderingTerm.desc(db.songs.message),
          ]);
    final seen = <int>{};
    return [
      for (final row in await find.get())
        if (seen.add(row.readTable(db.chats).id))
          (
            chat: _chat(row.readTable(db.chats)),
            song: _song(row.readTable(db.songs)),
          ),
    ];
  }

  /// Which of these files are in the library.
  Future<Set<String>> known(Iterable<String> files) async {
    final find = db.selectOnly(db.songs, distinct: true)
      ..addColumns([db.songs.uniqueId])
      ..where(
        db.songs.uniqueId.isIn(files) & db.songs.uniqueId.equals('').not(),
      );
    return {for (final row in await find.get()) row.read(db.songs.uniqueId)!};
  }

  /// How many chats each file is in, if more than one.
  Future<Map<String, int>> chatCounts(Iterable<String> files) async {
    final count = db.songs.chat.count(distinct: true);
    final find =
        db.selectOnly(db.songs).join([
            innerJoin(
              db.chats,
              db.chats.id.equalsExp(db.songs.chat),
              useColumns: false,
            ),
          ])
          ..addColumns([db.songs.uniqueId, count])
          ..where(
            db.songs.uniqueId.isIn(files) & db.songs.uniqueId.equals('').not(),
          )
          ..groupBy([db.songs.uniqueId], having: count.isBiggerThanValue(1));
    return {
      for (final row in await find.get())
        row.read(db.songs.uniqueId)!: row.read(count)!,
    };
  }

  /// Which of these [messages] a local search finds.
  Future<Set<int>> matching(
    int chat,
    String query,
    Iterable<int> messages,
  ) async {
    final find = db.selectOnly(db.songs)
      ..addColumns([db.songs.message])
      ..where(
        db.songs.message.isIn(messages) &
            _matches(db.songs, query, Within(chat: chat)),
      );
    return {for (final row in await find.get()) row.read(db.songs.message)!};
  }

  Future<void> played(Song song, {int? at}) => db.transaction(() async {
    if (song.uniqueId.isEmpty) return;
    // An old song has to be stored to show up in the history.
    final chat = await _chatRow(song.chatId);
    // A song from a profile has no message.
    if (chat != null && chat.older != _stranger && song.messageId > 0) {
      final copy = db.select(db.songs)
        ..where((s) => s.uniqueId.equals(song.uniqueId))
        ..limit(1);
      if (await copy.getSingleOrNull() == null) await keep(song);
    }
    await db
        .into(db.plays)
        .insertOnConflictUpdate(
          PlaysCompanion.insert(file: song.uniqueId, at: at ?? _now),
        );
  });

  Future<void> listened(Song song, {int? at}) async {
    if (song.uniqueId.isEmpty) return;
    await db
        .into(db.listens)
        .insert(ListensCompanion.insert(file: song.uniqueId, at: at ?? _now));
  }

  /// The songs played last, the latest first.
  Stream<List<Song>> recent(int limit) {
    final find = db.select(db.plays).join([crossJoin(db.songs)])
      ..where(
        db.plays.file.equalsExp(db.songs.uniqueId) &
            db.songs.listed.equals(true),
      )
      ..orderBy([OrderingTerm.desc(db.plays.at)])
      ..limit(limit);
    return find
        .watch()
        .map((rows) => [for (final row in rows) _song(row.readTable(db.songs))])
        .calm(sameSong);
  }

  Stream<List<Playlist>> playlists() => db
      .customSelect(
        'SELECT p.id AS list, p.name, s.* FROM playlists p LEFT JOIN ('
        'SELECT s.*, i.playlist, COUNT(*) OVER (PARTITION BY i.playlist) '
        'AS songs, ROW_NUMBER() OVER (PARTITION BY i.playlist '
        'ORDER BY i.position) AS place FROM playlist_songs i '
        'JOIN songs s ON s.unique_id = i.file AND ${_isNewest('s')}'
        ') s ON s.playlist = p.id AND s.place <= 4 '
        'ORDER BY p.id DESC, s.place',
        readsFrom: {db.playlists, db.playlistSongs, db.songs},
      )
      .watch()
      .map((rows) {
        final lists = <int, Playlist>{};
        for (final row in rows) {
          final id = row.read<int>('list');
          final list = lists[id] ??= (
            id: id,
            name: row.read<String>('name'),
            songs: row.readNullable<int>('songs') ?? 0,
            covers: [],
          );
          if (list.songs > 0) list.covers.add(_song(db.songs.map(row.data)));
        }
        return [...lists.values];
      });

  Future<int> addPlaylist(String name) =>
      db.into(db.playlists).insert(PlaylistsCompanion.insert(name: name));

  Future<void> renamePlaylist(int id, String name) =>
      (db.update(db.playlists)..where((p) => p.id.equals(id))).write(
        PlaylistsCompanion(name: Value(name)),
      );

  Future<void> deletePlaylist(int id) => db.transaction(() async {
    await (db.delete(
      db.playlistSongs,
    )..where((s) => s.playlist.equals(id))).go();
    await (db.delete(db.playlists)..where((p) => p.id.equals(id))).go();
    await _tidy();
  });

  Future<void> addTo(int playlist, Song song) => db.transaction(() async {
    if (song.uniqueId.isEmpty) return;
    await keep(song);
    // A song that is there already keeps its place.
    await db.customInsert(
      'INSERT OR IGNORE INTO playlist_songs (playlist, file, position) '
      'SELECT ?1, ?2, COALESCE(MAX(position), 0) + 1 FROM playlist_songs '
      'WHERE playlist = ?1',
      variables: [Variable(playlist), Variable(song.uniqueId)],
      updates: {db.playlistSongs},
    );
  });

  /// Puts the songs of a playlist in the order of [files].
  Future<void> arrange(int playlist, List<String> files) => db.batch((batch) {
    for (final (i, file) in files.indexed) {
      batch.update(
        db.playlistSongs,
        PlaylistSongsCompanion(position: Value(i + 1)),
        where: (s) => s.playlist.equals(playlist) & s.file.equals(file),
      );
    }
  });

  Future<void> saveArchive(Iterable<int> chats) => db.transaction(() async {
    final inside = db.select(db.folderChats)
      ..where((f) => f.folder.equals(archive));
    final old = {for (final row in await inside.get()) row.chat};
    final now = {...chats};
    final moved = old.difference(now).union(now.difference(old));
    if (moved.isEmpty) return;
    await (db.delete(
      db.folderChats,
    )..where((f) => f.folder.equals(archive))).go();
    await db.batch(
      (batch) => batch
        ..insert(
          db.folders,
          FoldersCompanion.insert(
            id: const Value(archive),
            name: 'Archived',
            place: 1 << 30,
          ),
          mode: InsertMode.insertOrIgnore,
        )
        ..insertAll(db.folderChats, [
          for (final chat in now)
            FolderChatsCompanion.insert(folder: archive, chat: chat),
        ]),
    );
    await _listAgain('chat IN (${moved.join(', ')})');
  });

  /// Whether songs from archived chats stay out of the lists.
  Stream<bool> hidesArchive() => db
      .select(db.syncState)
      .watchSingleOrNull()
      .map((row) => row?.hideArchive ?? true)
      .distinct();

  Future<void> hideArchive(bool on) => db.transaction(() async {
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(id: const Value(0), hideArchive: Value(on)),
        );
    await _listAgain(
      'chat IN (SELECT chat FROM folder_chats WHERE folder = $archive)',
    );
  });

  /// Replaces all folders except the archive.
  Future<void> saveFolders(
    List<({int id, String name, List<int> chats})> folders,
  ) => db.transaction(() async {
    await (db.delete(
      db.folders,
    )..where((f) => f.id.equals(archive).not())).go();
    await (db.delete(
      db.folderChats,
    )..where((f) => f.folder.equals(archive).not())).go();
    await db.batch((batch) {
      for (final (i, folder) in folders.indexed) {
        batch
          ..insert(
            db.folders,
            FoldersCompanion.insert(
              id: Value(folder.id),
              name: folder.name,
              place: i,
            ),
          )
          ..insertAll(db.folderChats, [
            for (final chat in {...folder.chats})
              FolderChatsCompanion.insert(folder: folder.id, chat: chat),
          ]);
      }
    });
  });

  /// The folders with music in them, in Telegram's order.
  Stream<List<ChatFolder>> folders() {
    final find =
        db.select(db.folders).join([
            innerJoin(
              db.folderChats,
              db.folderChats.folder.equalsExp(db.folders.id),
            ),
            innerJoin(db.chats, db.chats.id.equalsExp(db.folderChats.chat)),
          ])
          ..where(
            existsQuery(
              db.select(db.songs)..where((s) => s.chat.equalsExp(db.chats.id)),
            ),
          )
          ..orderBy([OrderingTerm.asc(db.folders.place)]);
    return find
        .watch()
        .map((rows) {
          final chats = <int, Set<int>>{};
          final names = <int, String>{};
          for (final row in rows) {
            final folder = row.readTable(db.folders);
            names[folder.id] = folder.name;
            (chats[folder.id] ??= {}).add(row.readTable(db.chats).id);
          }
          return [
            for (final MapEntry(key: id, value: name) in names.entries)
              (id: id, name: name, chats: chats[id]!),
          ];
        })
        .calm(
          (a, b) =>
              a.id == b.id && a.name == b.name && setEquals(a.chats, b.chats),
        );
  }

  Future<void> removeFrom(int playlist, Song song) async {
    await (db.delete(db.playlistSongs)..where(
          (s) => s.playlist.equals(playlist) & s.file.equals(song.uniqueId),
        ))
        .go();
    await _tidy();
  }

  int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Future<void> like(Song song, bool on, {int? at}) => db.transaction(() async {
    if (song.uniqueId.isEmpty) return;
    if (on) {
      await keep(song);
      await db
          .into(db.likes)
          .insertOnConflictUpdate(
            LikesCompanion.insert(file: song.uniqueId, date: at ?? _now),
          );
    } else {
      await (db.delete(
        db.likes,
      )..where((l) => l.file.equals(song.uniqueId))).go();
      await _tidy();
    }
  });

  /// The liked files, by [Song.uniqueId].
  Stream<Set<String>> likes() => db
      .select(db.likes)
      .watch()
      .map((rows) => {for (final row in rows) row.file});

  /// Chats without a kind or photo.
  Future<List<int>> withoutDetails() async {
    final find = db.select(db.chats)
      ..where((c) => c.kind.equalsValue(ChatKind.unknown));
    return [for (final chat in await find.get()) chat.id];
  }

  Stream<void> get changes => db.tableUpdates(
    TableUpdateQuery.onAllTables([
      db.songs,
      db.likes,
      db.playlistSongs,
      db.downloads,
      db.folderChats,
    ]),
  );

  /// Chats that need a search for older songs, and where it goes on.
  Future<List<({int id, int from})>> unfinished() async {
    final rows = await db
        .customSelect(
          'SELECT id, older, total, keep_all, CASE WHEN keep_all THEN 0 ELSE ('
          'SELECT COUNT(*) FROM (SELECT 1 FROM songs WHERE chat = chats.id '
          'AND message >= chats.older LIMIT $perChat)) END AS kept '
          'FROM chats WHERE older >= 0',
        )
        .get();
    final whole = await db
        .customSelect(
          'SELECT COALESCE(SUM((SELECT COUNT(*) FROM (SELECT 1 FROM songs '
          'WHERE chat = chats.id LIMIT $perChat))), 0) AS kept '
          'FROM chats WHERE older IS NULL AND NOT keep_all',
        )
        .getSingle();
    final all = rows.fold(
      whole.read<int>('kept'),
      (sum, row) => sum + row.read<int>('kept'),
    );
    return [
      for (final row in rows)
        if (row.read<int>('older') case final from
            when from == 0 ||
                row.read<bool>('keep_all') ||
                // One more page tells the total.
                row.readNullable<int>('total') == null ||
                all < room && row.read<int>('kept') < perChat)
          (id: row.read<int>('id'), from: from),
    ];
  }

  /// Your chats without songs so far.
  Stream<List<Chat>> waiting({bool archived = false}) => steady(
    _changesOf([db.chats, db.songs, db.folderChats, db.syncState]),
    () async => [
      for (final row
          in await db
              .customSelect(
                'SELECT id, title, kind, photo FROM (SELECT *, id AS chat FROM '
                "chats) c WHERE older >= 0 AND title != '' AND NOT EXISTS "
                '(SELECT 1 FROM songs WHERE chat = c.id) '
                '${archived ? '' : 'AND NOT ${isHidden('c')} '}ORDER BY title',
              )
              .get())
        Chat(
          row.read<int>('id'),
          row.read<String>('title'),
          kind: ChatKind.values[row.read<int>('kind')],
          photo: row.readNullable<Uint8List>('photo'),
        ),
    ],
    same: (a, b) => alike(a, b, sameChat),
    rest: (_) => const Duration(seconds: 2),
  );

  /// All chats of a folder, also those without music.
  Stream<Set<int>> inFolder(int folder) =>
      (db.select(db.folderChats)..where((f) => f.folder.equals(folder)))
          .watch()
          .map((rows) => {for (final row in rows) row.chat});

  Future<Set<int>> chatIds() async => {
    for (final chat in await db.select(db.chats).get())
      if (chat.older != _stranger) chat.id,
  };

  Future<SyncPoint> point() async {
    final row = await db.select(db.syncState).getSingleOrNull();
    if (row == null) return start;
    return (
      next: row.next,
      since: row.since,
      started: row.started,
      synced: row.synced,
    );
  }

  Future<void> clear() => db.transaction(() async {
    await db.delete(db.songs).go();
    await db.delete(db.chats).go();
    await db.delete(db.likes).go();
    await db.delete(db.plays).go();
    await db.delete(db.listens).go();
    await db.delete(db.playlists).go();
    await db.delete(db.playlistSongs).go();
    await db.delete(db.folders).go();
    await db.delete(db.folderChats).go();
    await db.delete(db.downloads).go();
    await db.delete(db.syncState).go();
  });

  Future<void> close() => db.close();

  /// With [listed], a folder is read by date instead of by chat.
  Expression<bool> _matches(
    $SongsTable s,
    String query,
    Within within, {
    bool? listed,
  }) {
    var test = switch (within.chat) {
      final chat? => s.chat.equals(chat),
      null when within._hasAll => _newest('songs'),
      // A partial index doesn't work with a variable.
      null => const CustomExpression<bool>('songs.listed = 1'),
    };
    if (within.folder case final folder?) {
      // The newest copy of a song can be in a chat outside the folder.
      test = CustomExpression<bool>(
        // The plus keeps SQLite from using the index on chats.
        '${listed == null ? '' : 'songs.listed = ${listed ? 1 : 0} AND +'}'
        'songs.chat IN (SELECT chat FROM folder_chats WHERE folder = $folder) '
        "AND (songs.unique_id = '' OR NOT EXISTS ("
        'SELECT 1 FROM songs other JOIN folder_chats f '
        'ON f.chat = other.chat AND f.folder = $folder '
        'WHERE other.unique_id = songs.unique_id '
        'AND (other.date, other.chat, other.message) > '
        '(songs.date, songs.chat, songs.message)))',
        watchedTables: [db.folderChats],
      );
    }
    if (within.liked) {
      test &= s.uniqueId.isInQuery(
        db.selectOnly(db.likes)..addColumns([db.likes.file]),
      );
    }
    if (within.saved) {
      test &= s.uniqueId.isInQuery(
        db.selectOnly(db.downloads)..addColumns([db.downloads.file]),
      );
    }
    if (within.artist case final artist?) {
      test &= s.who.equals(artistKey(artist));
    }
    if (within.atLeast case final seconds?) {
      test &= s.duration.isBiggerOrEqualValue(seconds);
    }
    if (within.atMost case final seconds?) {
      test &= s.duration.isSmallerOrEqualValue(seconds);
    }
    if (within.since case final time?) {
      test &= s.date.isBiggerOrEqualValue(time);
    }
    if (within.playlist case final playlist?) {
      test &= s.uniqueId.isInQuery(
        db.selectOnly(db.playlistSongs)
          ..addColumns([db.playlistSongs.file])
          ..where(db.playlistSongs.playlist.equals(playlist)),
      );
    }
    if (within.smart case final smart?) test &= _isSmart(smart);
    for (final word in words(query).split(' ')) {
      if (word.isEmpty) continue;
      test &= FunctionCallExpression<int>('instr', [
        s.words,
        Variable(word),
      ]).isBiggerThanValue(0);
    }
    return test;
  }

  static const _month = 30 * 86400;

  Expression<bool> _isSmart(Smart smart) => switch (smart) {
    Smart.mostPlayed => CustomExpression(
      'songs.unique_id IN (SELECT file FROM listens)',
      watchedTables: [db.listens],
    ),
    // Liked or often played, but not in the last two months.
    Smart.forgotten => CustomExpression(
      'songs.unique_id IN ('
      'SELECT file FROM likes WHERE date < ${_now - 2 * _month} UNION '
      'SELECT file FROM listens GROUP BY file HAVING COUNT(*) >= 3) '
      'AND songs.unique_id NOT IN '
      '(SELECT file FROM plays WHERE at > ${_now - 2 * _month})',
      watchedTables: [db.likes, db.listens, db.plays],
    ),
    Smart.popular => CustomExpression(
      'songs.views > 0 AND songs.date > ${_now - _month}',
    ),
  };

  /// The files these messages had before.
  Future<List<SongRow>> _rows(List<Song> songs) async {
    final byChat = <int, List<int>>{};
    for (final song in songs) {
      (byChat[song.chatId] ??= []).add(song.messageId);
    }
    return [
      for (final MapEntry(:key, :value) in byChat.entries)
        ...await _rowsOf(key, value),
    ];
  }

  Future<List<SongRow>> _rowsOf(int chatId, List<int> messageIds) => (db.select(
    db.songs,
  )..where((s) => s.chat.equals(chatId) & s.message.isIn(messageIds))).get();

  /// SQLite allows only so many variables in a query.
  static Iterable<List<String>> _parts(Iterable<String> files) sync* {
    final all = [...files];
    for (var at = 0; at < all.length; at += 10000) {
      yield all.sublist(at, min(at + 10000, all.length));
    }
  }

  /// Picks the listed copy of each file again.
  Future<void> _relist(Set<String> files) async {
    for (final some in _parts(files)) {
      await _setListed(
        'unique_id IN (${List.filled(some.length, '?').join(', ')})',
        [for (final file in some) Variable(file)],
      );
    }
  }

  Future<void> _listAgain(String test) =>
      _setListed('unique_id IN (SELECT unique_id FROM songs WHERE $test)');

  Future<void> _setListed(String test, [List<Variable> values = const []]) =>
      db.customUpdate(
        '$relist WHERE $test',
        variables: values,
        updates: {db.songs},
      );

  /// The newest copy of a file in any chat.
  static String _isNewest(String table) =>
      "($table.unique_id = '' OR NOT EXISTS ("
      'SELECT 1 FROM songs newer WHERE newer.unique_id = $table.unique_id '
      'AND (newer.date, newer.chat, newer.message) > '
      '($table.date, $table.chat, $table.message)))';

  Expression<bool> _newest(String table) =>
      CustomExpression(_isNewest(table), watchedTables: [db.songs]);

  SongsCompanion _row(Song song) => SongsCompanion.insert(
    chat: song.chatId,
    message: song.messageId,
    uniqueId: song.uniqueId,
    remoteId: song.remoteId,
    title: song.title,
    artist: song.artist,
    who: Value(artistKey(song.artist)),
    mime: song.mime,
    size: song.size,
    duration: song.duration,
    date: song.date,
    cover: Value(song.tinyCover),
    words: foldedName(song.title, song.artist),
    listed: true,
    views: Value(song.fame.views),
    reactions: Value(song.fame.reactions),
    emoji: Value(song.fame.emoji),
  );

  Chat _chat(ChatRow row) =>
      Chat(row.id, row.title, kind: row.kind, photo: row.photo);

  Song _song(SongRow row) => Song(
    chatId: row.chat,
    messageId: row.message,
    uniqueId: row.uniqueId,
    remoteId: row.remoteId,
    title: row.title,
    artist: row.artist,
    mime: row.mime,
    size: row.size,
    duration: row.duration,
    date: row.date,
    tinyCover: row.cover,
    fame: (views: row.views, reactions: row.reactions, emoji: row.emoji),
  );
}
