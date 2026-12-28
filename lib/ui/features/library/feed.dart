import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/listening.dart';
import 'package:gramix/playback/playback.dart';

final libraryProvider = Provider<Library?>(
  (ref) => ref.watch(sessionProvider.select((s) => s.library?.library)),
);

/// Starts empty for each account. A plain stream provider keeps old data.
Provider<AsyncValue<T>> _from<T>(Stream<T> Function(Library library) find) {
  final each = StreamProvider.autoDispose.family<T, Library>(
    (ref, library) => find(library),
  );
  return Provider((ref) {
    final library = ref.watch(libraryProvider);
    return library == null ? AsyncLoading<T>() : ref.watch(each(library));
  });
}

/// Every chat with music, also the archived ones.
final everyChatProvider = _from((library) => library.chats());

/// Your chats without songs so far. With true also the archived ones.
final waitingChatsProvider = StreamProvider.autoDispose
    .family<List<Chat>, bool>(
      (ref, archived) =>
          ref.watch(libraryProvider)?.waiting(archived: archived) ??
          Stream.value(const []),
    );
final inFolderProvider = StreamProvider.autoDispose.family<Set<int>, int>(
  (ref, folder) =>
      ref.watch(libraryProvider)?.inFolder(folder) ?? Stream.value(const {}),
);
final hidesArchiveProvider = _from((library) => library.hidesArchive());

/// Without the archived ones, unless you want to see them.
final chatsProvider = Provider<AsyncValue<List<ChatSongs>>>((ref) {
  final every = ref.watch(everyChatProvider);
  final hides = ref.watch(hidesArchiveProvider);
  final folders = ref.watch(chatFoldersProvider);
  if (hides.isLoading || folders.isLoading) return const AsyncLoading();
  final hidden = hides.value == false ? null : archiveIn(folders.value);
  if (hidden == null) return every;
  return every.whenData(
    (chats) => [
      for (final c in chats)
        if (!hidden.chats.contains(c.chat.id)) c,
    ],
  );
});

/// Null when no archived chat has music.
ChatFolder? archiveIn(List<ChatFolder>? folders) =>
    folders?.where((folder) => folder.id == archive).firstOrNull;

final chatFoldersProvider = _from((library) => library.folders());
final recentProvider = _from((library) => library.recent(20));
final artistsProvider = _from((library) => library.artists());
final artistSongProvider = FutureProvider.autoDispose.family<Song?, String>((
  ref,
  name,
) async {
  // A new song can bring a new picture.
  ref.watch(artistsProvider);
  return ref.watch(libraryProvider)?.newestOf(name);
});
final playlistsProvider = _from((library) => library.playlists());

final everywhereProvider =
    StreamProvider.autoDispose<({int songs, int open, int chats})>(
      (ref) => ref.watch(libraryProvider)?.everywhere() ?? const Stream.empty(),
    );

final chatDepthProvider = StreamProvider.autoDispose.family<ChatDepth?, int>(
  (ref, chat) =>
      ref.watch(libraryProvider)?.depth(chat) ?? const Stream.empty(),
);

typedef Section = ({bool liked, bool saved, Smart? smart});

const Section likedSection = (liked: true, saved: false, smart: null);
const Section savedSection = (liked: false, saved: true, smart: null);
const Section everySection = (liked: false, saved: false, smart: null);
Section smartSection(Smart list) => (liked: false, saved: false, smart: list);

/// The song on top of a list, for its picture.
final topSongProvider = FutureProvider.autoDispose.family<Song?, Section>((
  ref,
  section,
) async {
  final (:liked, :saved, :smart) = section;
  if (saved) ref.watch(savesProvider);
  if (smart != null) {
    ref.watch(smartCountProvider(smart));
  } else if (!saved) {
    ref.watch(songCountProvider(liked));
  }
  final within = Within(liked: liked, saved: saved, smart: smart);
  final songs = await ref
      .watch(libraryProvider)
      ?.page(within: within, order: within.order, limit: 1);
  return songs?.firstOrNull;
});

final folderCountProvider = StreamProvider.autoDispose.family<int, int>(
  (ref, folder) =>
      ref.watch(libraryProvider)?.count(within: Within(folder: folder)) ??
      Stream.value(0),
);

final chatProvider = Provider.family<Chat?, int>((ref, id) {
  final mine = ref.watch(everyChatProvider).value;
  if (mine == null) return null;
  return mine.where((c) => c.chat.id == id).firstOrNull?.chat ??
      ref.watch(libraryProvider)?.met(id) ??
      ref.watch(_strangerProvider(id)).value;
});

/// A chat you are not in, but have songs from.
final _strangerProvider = FutureProvider.autoDispose.family<Chat?, int>(
  (ref, id) async => ref.watch(libraryProvider)?.chat(id),
);

final likesProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(libraryProvider)?.likes() ?? Stream.value(const {}),
);

/// Null when this build can't save songs.
final downloadsProvider = Provider<Downloads?>(
  (ref) => ref.watch(sessionProvider.select((s) => s.library?.downloads)),
);

final savesProvider = StreamProvider<Map<String, SaveState>>(
  (ref) => ref.watch(libraryProvider)?.saves() ?? Stream.value(const {}),
);

final savedSizeProvider = StreamProvider<int>(
  (ref) => ref.watch(libraryProvider)?.savedSize() ?? Stream.value(0),
);

/// Why a song could not be saved, by [Song.uniqueId].
final saveProblemProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  file,
) async {
  ref.watch(savesProvider.select((s) => s.value?[file]));
  return ref.watch(libraryProvider)?.saveProblem(file);
});

final songCountProvider = StreamProvider.family<int, bool>(
  (ref, liked) =>
      ref.watch(libraryProvider)?.count(within: Within(liked: liked)) ??
      Stream.value(0),
);

final smartCountProvider = StreamProvider.family<int, Smart>(
  (ref, smart) =>
      ref.watch(libraryProvider)?.count(within: Within(smart: smart)) ??
      Stream.value(0),
);

/// The posts of a file, one for each chat.
final copiesProvider = FutureProvider.autoDispose
    .family<List<({Chat chat, Song song})>, String>(
      (ref, file) async =>
          await ref.watch(libraryProvider)?.copies(file) ?? const [],
    );

final postProvider = FutureProvider.autoDispose.family<Post?, Song>((
  ref,
  song,
) async {
  final online = ref.watch(
    sessionProvider.select((s) => s.stage == SessionStage.ready),
  );
  if (!online || song.chatId == 0 || song.messageId <= 0) return null;
  return ref.read(sessionProvider.notifier).client?.postOf(song);
});

final fameProvider = StreamProvider.autoDispose.family<Fame, Song>(
  (ref, song) =>
      ref.watch(libraryProvider)?.fame(song) ?? Stream.value(song.fame),
);

/// The current song, playing or not.
final currentSongProvider = StreamProvider<Song?>((ref) {
  final audio = ref.watch(playbackProvider);
  return audio.mediaItem
      .map((_) => audio.playQueue.value.current?.item.song)
      .distinct((a, b) => a?.key == b?.key);
});

/// Saves what was played. It has to be watched to work.
final historyProvider = Provider<void>((ref) {
  final audio = ref.watch(playbackProvider);
  final library = ref.watch(libraryProvider);
  if (library == null) return;
  final listening = Listening((song) => library.listened(song).ignore());
  String? last;
  final playing = audio.playbackState.listen((state) {
    final song = audio.playQueue.value.current?.item.song;
    listening.update(
      song,
      playing:
          state.playing && state.processingState == AudioProcessingState.ready,
      at: state.updatePosition,
    );
    if (!state.playing || song == null || song.key == last) return;
    last = song.key;
    library.played(song).ignore();
  });
  ref.onDispose(() {
    playing.cancel();
    listening.stop();
  });
});

/// The progress of the indexer, or null when there is nothing to say.
String? searchNote(BuildContext context, IndexStatus index) => switch (index) {
  (stage: IndexStage.waiting, :final until?) =>
    'Telegram asked us to wait until '
        '${TimeOfDay.fromDateTime(until).format(context)}',
  (stage: IndexStage.running || IndexStage.waiting, until: _) =>
    'Still looking for songs',
  (stage: IndexStage.retrying, until: _) => 'Connection lost, trying again',
  (stage: IndexStage.failed, until: _) =>
    'The search for songs stopped. It goes on when you connect again.',
  (stage: IndexStage.damaged, until: _) =>
    'The list of songs on this phone is damaged. You can make a new one on the '
        'Home page.',
  _ => null,
};
