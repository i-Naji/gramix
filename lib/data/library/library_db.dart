import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart' show NativeDatabase, SqliteException;
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/song.dart';

part 'library_db.g.dart';

/// Every audio message, copies included.
@DataClassName('SongRow')
// Has the words in it, so a search doesn't read the table.
@TableIndex(
  name: 'songs_all',
  columns: {#listed, #date, #chat, #message, #words},
)
@TableIndex(name: 'songs_chat', columns: {#chat, #date, #message, #duration})
// Finds the newest copy of a file.
@TableIndex(name: 'songs_copies', columns: {#uniqueId, #date, #chat, #message})
@TableIndex.sql(
  'CREATE INDEX songs_artists ON songs (artist, who, listed) WHERE listed = 1',
)
@TableIndex.sql(
  'CREATE INDEX songs_who ON songs '
  '(who, date, chat, message, listed) WHERE listed = 1',
)
class Songs extends Table {
  IntColumn get chat => integer()();
  IntColumn get message => integer()();

  /// The same for every copy of a file.
  TextColumn get uniqueId => text()();
  TextColumn get remoteId => text()();
  TextColumn get title => text()();
  TextColumn get artist => text()();

  /// The artist as [artistKey] has it.
  TextColumn get who => text().withDefault(const Constant(''))();
  TextColumn get mime => text()();
  IntColumn get size => integer()();
  IntColumn get duration => integer()();

  /// Unix seconds.
  IntColumn get date => integer()();
  BlobColumn get cover => blob().nullable()();

  /// Title and artist, folded for searching.
  TextColumn get words => text()();

  /// True for the newest copy of a file that isn't hidden.
  BoolColumn get listed => boolean()();

  IntColumn get views => integer().withDefault(const Constant(0))();
  IntColumn get reactions => integer().withDefault(const Constant(0))();
  TextColumn get emoji => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {chat, message};
}

@DataClassName('ChatRow')
class Chats extends Table {
  IntColumn get id => integer()();
  TextColumn get title => text()();

  /// Where older songs start: 0 not looked yet, null all here, -1 a stranger.
  IntColumn get older => integer().nullable()();

  /// How many songs Telegram counts.
  IntColumn get total => integer().nullable()();

  BoolColumn get keepAll => boolean().withDefault(const Constant(false))();

  IntColumn get kind => intEnum<ChatKind>().withDefault(const Constant(0))();
  BlobColumn get photo => blob().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Liked files, so every copy is liked at once.
class Likes extends Table {
  TextColumn get file => text()();
  IntColumn get date => integer()();

  @override
  Set<Column> get primaryKey => {file};
}

class Plays extends Table {
  TextColumn get file => text()();
  IntColumn get at => integer()();

  @override
  Set<Column> get primaryKey => {file};
}

/// Every time a file was listened to, in Unix seconds.
@DataClassName('ListenRow')
@TableIndex(name: 'listens_file', columns: {#file, #at})
class Listens extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get file => text()();
  IntColumn get at => integer()();
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
}

class PlaylistSongs extends Table {
  IntColumn get playlist => integer()();
  TextColumn get file => text()();

  IntColumn get position => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {playlist, file};
}

@DataClassName('FolderRow')
class Folders extends Table {
  IntColumn get id => integer()();
  TextColumn get name => text()();
  IntColumn get place => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class FolderChats extends Table {
  IntColumn get folder => integer()();
  IntColumn get chat => integer()();

  @override
  Set<Column> get primaryKey => {folder, chat};
}

/// Songs to keep on the phone, by file.
@DataClassName('DownloadRow')
class Downloads extends Table {
  TextColumn get file => text()();
  IntColumn get at => integer()();

  /// Null until the song is saved.
  TextColumn get name => text().nullable()();
  TextColumn get cover => text().nullable()();

  IntColumn get size => integer().nullable()();

  TextColumn get problem => text().nullable()();

  @override
  Set<Column> get primaryKey => {file};
}

/// One row: how far the indexer got.
@DataClassName('SyncRow')
class SyncState extends Table {
  IntColumn get id => integer().withDefault(const Constant(0))();

  /// The offset of the next page. Empty at the start.
  TextColumn get next => text().withDefault(const Constant(''))();

  /// The run only looks at messages from this time on.
  IntColumn get since => integer().withDefault(const Constant(0))();

  /// When the current run started, or 0.
  IntColumn get started => integer().withDefault(const Constant(0))();

  /// When the last finished run started, or 0.
  IntColumn get synced => integer().withDefault(const Constant(0))();

  BoolColumn get hideArchive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

const keptPerChat = 5000;

/// The files that are used somewhere. They are never removed.
const filesInUse =
    'SELECT file FROM likes UNION SELECT file FROM playlist_songs '
    'UNION SELECT file FROM downloads UNION SELECT file FROM plays '
    'UNION SELECT file FROM listens';

String isHidden(String table) =>
    '($table.chat IN (SELECT chat FROM folder_chats WHERE folder = 1) '
    'AND COALESCE((SELECT hide_archive FROM sync_state), 1))';

/// Picks the listed copy of each file.
final relist =
    'UPDATE songs SET listed = NOT ${isHidden('songs')} '
    "AND (unique_id = '' OR NOT EXISTS ("
    'SELECT 1 FROM songs AS other WHERE other.unique_id = songs.unique_id '
    'AND (other.date, other.chat, other.message) > '
    '(songs.date, songs.chat, songs.message) '
    'AND NOT ${isHidden('other')}))';

/// Whether the file itself is broken.
bool isDamage(Object error) =>
    switch (error is DriftRemoteException ? error.remoteCause : error) {
      // SQLITE_CORRUPT and SQLITE_NOTADB.
      SqliteException(resultCode: 11 || 26) => true,
      _ => false,
    };

@DriftDatabase(
  tables: [
    Songs,
    Chats,
    Likes,
    Plays,
    Listens,
    Playlists,
    PlaylistSongs,
    Folders,
    FolderChats,
    Downloads,
    SyncState,
  ],
)
class LibraryDb extends _$LibraryDb {
  LibraryDb(super.e);

  /// Uses background isolates, with extra ones for reading.
  LibraryDb.open(String folder)
    : super(
        NativeDatabase.createBackgroundConnection(
          File('$folder/library.sqlite'),
          readPool: 3,
          setup: (file) => file
            ..execute('PRAGMA busy_timeout = 10000')
            ..execute('PRAGMA journal_mode = WAL')
            ..execute('PRAGMA synchronous = NORMAL')
            // Android has no folder for temporary files that SQLite knows.
            ..execute('PRAGMA temp_store = MEMORY'),
        ),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration =>
      MigrationStrategy(beforeOpen: (_) => _shrink());

  Future<void> _shrink() async {
    Future<int> ask(String name) async =>
        (await customSelect('PRAGMA $name').getSingle()).data.values.first
            as int;
    try {
      final free = await ask('freelist_count');
      if (free < 5000 || free * 2 < await ask('page_count')) return;
      await customStatement('VACUUM');
      await customSelect('PRAGMA wal_checkpoint(TRUNCATE)').get();
    } catch (_) {
      // It needs some room itself. The next start tries again.
    }
  }
}
