import 'package:drift/drift.dart';
import 'package:gramix/data/library/calm.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/words.dart';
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
  const Within({this.chat, this.playlist, this.folder});
  final int? chat, playlist, folder;
}

typedef Totals = ({int songs, Duration length});

class Library {
  Library(this.db);
  final LibraryDb db;

  static const SyncPoint start = (next: '', since: 0, started: 0, synced: 0);

  /// Adds or updates [songs], and saves [point] in the same transaction.
  Future<void> save(
    List<Song> songs, {
    Iterable<Chat> chats = const [],
    SyncPoint? point,
  }) => db.transaction(() async {
    await db.batch((batch) {
      batch
        ..insertAllOnConflictUpdate(db.chats, [
          for (final chat in chats)
            ChatsCompanion.insert(
              id: Value(chat.id),
              title: chat.title,
              kind: Value(chat.kind),
              photo: Value(chat.photo),
            ),
        ])
        ..insertAllOnConflictUpdate(db.songs, [
          for (final song in songs) _row(song),
        ]);
    });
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

  /// Used in [Chats.older] for a chat you are not in.
  static const _stranger = -1;

  Future<void> describe(Chat chat) =>
      (db.update(db.chats)..where((c) => c.id.equals(chat.id))).write(
        ChatsCompanion(
          title: Value(chat.title),
          kind: Value(chat.kind),
          photo: Value(chat.photo),
        ),
      );

  /// Songs after [after].
  Future<List<Song>> page({
    String query = '',
    Within within = const Within(),
    Song? after,
    int limit = 100,
    bool shuffled = false,
  }) async {
    final rows = await _find(
      query: query,
      within: within,
      after: after,
      limit: limit,
      shuffled: shuffled,
    ).get();
    return [for (final row in rows) _song(row)];
  }

  SimpleSelectStatement<$SongsTable, SongRow> _find({
    String query = '',
    Within within = const Within(),
    Song? after,
    required int limit,
    bool shuffled = false,
  }) {
    final find = db.select(db.songs)
      ..where((s) => _matches(s, query, within))
      ..orderBy([
        if (shuffled) (_) => OrderingTerm.random(),
        (s) => OrderingTerm.desc(s.date),
        (s) => OrderingTerm.desc(s.chat),
        (s) => OrderingTerm.desc(s.message),
      ])
      ..limit(limit);
    if (after == null) return find;
    final here = '${after.date}, ${after.chatId}, ${after.messageId}';
    return find..where(
      (_) => CustomExpression<bool>(
        '(songs.date, songs.chat, songs.message) < ($here)',
      ),
    );
  }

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
        if (within.playlist != null) db.playlistSongs,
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
    if (within.playlist case final playlist?) {
      test &= s.uniqueId.isInQuery(
        db.selectOnly(db.playlistSongs)
          ..addColumns([db.playlistSongs.file])
          ..where(db.playlistSongs.playlist.equals(playlist)),
      );
    }
    for (final word in words(query).split(' ')) {
      if (word.isEmpty) continue;
      test &= FunctionCallExpression<int>('instr', [
        s.words,
        Variable(word),
      ]).isBiggerThanValue(0);
    }
    return test;
  }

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
