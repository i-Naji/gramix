import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/core/logo.dart';
import 'package:gramix/data/library/backup.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart' hide Downloads, SongRow;
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/event_log.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/ui/features/find/far_page.dart';
import 'package:gramix/ui/features/settings/connection_title.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/settings/proxy_page.dart';
import 'package:gramix/ui/app.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/library/song_row.dart';
import 'package:gramix/ui/features/library/song_page.dart';
import 'package:gramix/ui/features/player/full_player.dart';
import 'package:gramix/ui/features/player/mini_player.dart';
import 'package:gramix/ui/features/player/player_lift.dart';
import 'package:gramix/ui/features/player/queue_page.dart';
import 'package:gramix/ui/features/player/speed_sheet.dart';
import 'package:gramix/ui/features/library/artists_page.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/shell/shell.dart';

import 'fake_client.dart';
import 'fake_player.dart';
import 'songs.dart';

class ReadySession extends SessionController {
  ReadySession(this.client, this.sync);
  @override
  final TelegramClient client;
  final LibrarySync sync;
  @override
  Library get songs => sync.library;
  @override
  Playable playableFrom(Song song) => playable(() => client, song);
  @override
  bool held = false;
  void change(SessionState Function(SessionState) to) => state = to(state);
  int replaced = 0, backups = 0;
  FoundBackup? backup;
  Completer<void>? sending;
  Object? wrong;
  final restored = <Json>[];
  @override
  Future<void> backUp() async {
    await sending?.future;
    if (wrong != null) throw wrong!;
    backups++;
  }

  @override
  Future<FoundBackup?> findBackup() async => backup;
  @override
  Future<void> restore(FoundBackup backup) async => restored.add(backup.kept);
  bool out = false;
  @override
  Future<bool> signOut() async => out = true;
  @override
  Future<void> replaceLibrary() async => replaced++;
  @override
  SessionState build() => SessionState(
    stage: SessionStage.ready,
    connection: 'connectionStateReady',
    library: sync,
  );
}

class _FixedSync extends LibrarySync {
  _FixedSync(super.library, this.status) : super(busy: () => false);
  @override
  final ValueNotifier<IndexStatus> status;
}

class _BrokenLibrary extends Library {
  _BrokenLibrary(super.db);
  @override
  Future<List<Song>> songsInUse() async => throw Exception('damaged');
}

class _SlowLibrary extends Library {
  _SlowLibrary(super.db);
  final list = Completer<void>(), sums = Completer<void>();

  @override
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
    await list.future;
    return super.page(
      query: query,
      within: within,
      after: after,
      limit: limit,
      shuffled: shuffled,
      order: order,
      backwards: backwards,
      from: from,
    );
  }

  @override
  Stream<Totals> totals({
    String query = '',
    Within within = const Within(),
  }) async* {
    await sums.future;
    yield* super.totals(query: query, within: within);
  }
}

void main() {
  // Widget tests can't wait for files.
  final noFile = EventLog(() async => throw const FileSystemException());
  late Playback audio;
  late Library library;
  late FakeClient client;
  late ReadySession session;
  late Downloads downloads;

  Future<void> show(
    WidgetTester tester, {
    List<Song>? songs,
    Future<void> Function(Library)? fill,
    double text = 1,
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.dark,
    Widget home = const Shell(),
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    client = FakeClient()..finds = true;
    library = Library(LibraryDb(NativeDatabase.memory()));
    if (fill != null) {
      await fill(library);
    } else {
      await library.save(
        songs ?? [for (var i = 0; i < 5; i++) song(i, artist: 'Raha')],
        chats: const [
          Chat(1, 'Night Tapes', kind: ChatKind.channel),
          Chat(2, 'Friends', kind: ChatKind.group),
        ],
        whole: true,
      );
    }
    // Files need real time.
    await tester.runAsync(() async {
      downloads = Downloads(library, '/nowhere');
      await downloads.ready;
    });
    audio = Playback(
      createPlayer: ControlledPlayer.new,
      openServer: () => Completer<RangeServer>().future,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          eventLogProvider.overrideWithValue(noFile),
          playbackProvider.overrideWithValue(audio),
          sessionProvider.overrideWith(
            () => session = ReadySession(
              client,
              LibrarySync(library, busy: () => false, downloads: downloads),
            ),
          ),
        ],
        child: MaterialApp(
          theme: gramixTheme(brightness),
          builder: (_, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: text,
            maxScaleFactor: text,
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// A loading song shows a spinner, so pumpAndSettle would never end.
  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The database ends its streams with timers.
  Future<void> leave(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await library.close();
  }

  Finder tab(String name) => find.text(name).last;

  Finder smallCover() => find
      .descendant(of: find.byType(MiniPlayer), matching: find.byType(SongArt))
      .first;

  Future<void> openChat(WidgetTester tester) async {
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night Tapes').last);
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.tap(find.byTooltip('More').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(name).last);
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  List<String> queued() => [
    for (final e in audio.playQueue.value.entries) e.item.song.title,
  ];

  testWidgets('an open list moves to the library that replaces it', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    final old = library;
    library = Library(LibraryDb(NativeDatabase.memory()));
    await library.save(
      [song(50, title: 'Found again')],
      chats: const [Chat(1, 'Night Tapes', kind: ChatKind.channel)],
      whole: true,
    );
    final sync = LibrarySync(library, busy: () => false, downloads: downloads);
    session.change((s) => s.copyWith(library: sync));
    await tester.pumpAndSettle();
    expect(find.text('Found again').hitTestable(), findsOneWidget);
    await leave(tester);
    await old.close();
  });

  testWidgets('a list that is not read yet shows rows that wait', (
    tester,
  ) async {
    await show(tester);
    final slow = _SlowLibrary(library.db);
    final status = ValueNotifier((stage: IndexStage.running, until: null));
    session.change((s) => s.copyWith(library: _FixedSync(slow, status)));
    await tester.pumpAndSettle();
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night Tapes').last);
    await wait(tester);
    expect(find.byType(EmptyLines), findsOneWidget);
    expect(find.textContaining('looking for songs'), findsNothing);
    expect(find.textContaining('0 songs'), findsNothing);
    slow.list.complete();
    await wait(tester);
    expect(find.byType(EmptyLines), findsNothing);
    expect(find.text('Song 3').hitTestable(), findsOneWidget);
    expect(find.textContaining('looking for songs'), findsNothing);
    expect(find.textContaining('No songs'), findsNothing);
    slow.sums.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('5 songs').hitTestable(), findsWidgets);
    await leave(tester);
  });

  testWidgets('an open playlist closes when its library is replaced', (
    tester,
  ) async {
    await show(
      tester,
      home: const SongPage(title: 'Road', within: Within(playlist: 1)),
    );
    final page = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      page.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const SongPage(title: 'Night', within: Within(playlist: 1)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(page.canPop(), isTrue);
    final old = library;
    library = Library(LibraryDb(NativeDatabase.memory()));
    final sync = LibrarySync(library, busy: () => false, downloads: downloads);
    session.change((s) => s.copyWith(library: sync));
    await tester.pumpAndSettle();
    expect(page.canPop(), isFalse);
    await leave(tester);
    await old.close();
  });

  testWidgets('a damaged library says so and asks before it goes', (
    tester,
  ) async {
    await show(tester);
    expect(find.textContaining('is damaged'), findsNothing);
    library.failed(
      SqliteException(extendedResultCode: 11, message: 'malformed'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('is damaged'), findsOneWidget);
    await tester.tap(find.text('Make a new list'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Likes, playlists'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.replaced, 0);
    await tester.tap(find.text('Make a new list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a new list').last);
    await tester.pumpAndSettle();
    expect(session.replaced, 1);
    await leave(tester);
  });

  testWidgets('home shows the newest song of each chat', (tester) async {
    await show(
      tester,
      songs: [
        song(1),
        song(2, title: 'Pine'),
        song(3, chat: 2, title: 'Moon'),
      ],
    );
    expect(find.text('New in chats'), findsOneWidget);
    expect(find.text('Pine'), findsOneWidget);
    expect(find.text('Moon'), findsOneWidget);
    expect(find.text('Song 1'), findsNothing);
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(find.text('Pine'), findsNothing);
    expect(find.text('Moon'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a played song shows up under recently played', (tester) async {
    await show(tester);
    expect(find.text('Recently played'), findsNothing);
    await tester.runAsync(() => library.played(song(2)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Recently played'), findsOneWidget);
    expect(find.text('Song 2'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('tapping a song in a chat queues the list from there', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    expect(find.textContaining('Channel, 5 songs'), findsOneWidget);
    await tester.tap(find.text('Song 2'));
    await wait(tester);
    expect(queued(), ['Song 4', 'Song 3', 'Song 2', 'Song 1', 'Song 0']);
    expect(audio.playQueue.value.current?.item.song.title, 'Song 2');
    await leave(tester);
  });

  testWidgets('tabs keep their pages', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Playlists'), findsOneWidget);
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Shuffle'), findsOneWidget);
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Shuffle'), findsNothing);
    await leave(tester);
  });

  testWidgets('back closes the page, then goes home', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Shuffle'), findsNothing);
    expect(find.text('Find a chat'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('New in chats'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('android leaves the back button to us', (tester) async {
    bool? ours;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          ours = call.arguments as bool;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await show(tester);
    expect(ours, isTrue);
    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();
    expect(ours, isTrue);
    await tester.tap(find.text('Night Tapes'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(ours, isTrue);
    await leave(tester);
  });

  testWidgets('the player opens from the small one and back closes it', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 2'));
    await wait(tester);
    await tester.tap(find.byTooltip('Next').last);
    await wait(tester);
    await tester.drag(find.text('Song 1').last, const Offset(0, -500));
    await wait(tester);
    expect(find.text('Playing from'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester);
    expect(find.text('Playing from'), findsNothing);
    await leave(tester);
  });

  testWidgets('the song sheet plays next, and lists the chats', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'Pine', unique: 'p'),
        song(2, chat: 2, title: 'Pine', unique: 'p'),
        song(3, title: 'Moon'),
      ],
    );
    await openChat(tester);
    await tester.tap(find.text('Moon'));
    await wait(tester);
    await tester.longPress(find.text('Pine'));
    await wait(tester);
    expect(find.text('Found in 2 chats'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Play next')).dy,
      lessThan(tester.getTopLeft(find.text('Found in 2 chats')).dy),
    );
    expect(find.text('Friends'), findsOneWidget);
    await tester.tap(find.text('Play next'));
    await wait(tester);
    expect(queued(), ['Moon', 'Pine', 'Pine']);
    await leave(tester);
  });

  testWidgets('a song goes into a new playlist', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.longPress(find.text('Song 3'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add to playlist'));
    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Focus');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();
    expect(find.text('Song 3'), findsOneWidget);
    expect(find.text('Song 2'), findsNothing);
    await leave(tester);
  });

  testWidgets('the last song of a list stays clear of the bars', (
    tester,
  ) async {
    await show(tester, songs: [for (var i = 0; i < 60; i++) song(i)]);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.fling(
        find.byType(CustomScrollView).last,
        const Offset(0, -500),
        9000,
      );
      await tester.pumpAndSettle();
    }
    expect(
      tester.getBottomLeft(find.text('Song 0')).dy,
      lessThan(tester.getTopLeft(tab('Home')).dy - 40),
    );
    await leave(tester);
  });

  testWidgets('the keyboard leaves the size of the results alone', (
    tester,
  ) async {
    await show(tester, songs: [for (var i = 0; i < 60; i++) song(i)]);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'song');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final list = find.byType(CustomScrollView).last;
    final before = tester.getSize(list);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    expect(tester.getSize(list), before);
    final at = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    at.position.jumpTo(at.position.maxScrollExtent);
    await tester.pumpAndSettle();
    at.position.jumpTo(at.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byType(SongRow).last).dy,
      lessThanOrEqualTo(844 - 300),
    );
    await leave(tester);
  });

  testWidgets('a row you reach with the tab key is not behind the bars', (
    tester,
  ) async {
    await show(tester, songs: [for (var i = 0; i < 60; i++) song(i)]);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    final bars = tester.getTopLeft(find.byType(Glass).last).dy;
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final now = FocusManager.instance.primaryFocus!;
      if (now.context!.findAncestorWidgetOfExactType<SongRow>() == null) {
        continue;
      }
      expect(now.rect.bottom, lessThanOrEqualTo(bars));
    }
    expect(find.text('Song 59'), findsNothing);
    await leave(tester);
  });

  testWidgets('downloads open after a playlist was put in order', (
    tester,
  ) async {
    await show(tester);
    await tester.runAsync(() async {
      final id = await library.addPlaylist('Focus');
      await library.addTo(id, song(1));
      await library.addTo(id, song(2));
    });
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();
    await pick(tester, 'Change order');
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Downloads'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the artist you typed comes first', (tester) async {
    await show(
      tester,
      songs: [
        for (final (i, artist) in const [
          '2Pac, Eminem',
          'Eminem',
          'Eminem',
          'E-minem',
          'Eminem Fans',
          'Eminem Fans',
          'Eminem Fans',
          'Eminem Fans',
        ].indexed)
          song(i, artist: artist),
      ],
    );
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'eminem');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
      [
        for (final row in tester.widgetList<ArtistRow>(find.byType(ArtistRow)))
          (row.artist.words.split('\n').first, row.artist.songs),
      ],
      [('eminem', 3), ('eminem fans', 4), ('2pac, eminem', 1)],
    );
    await leave(tester);
  });

  testWidgets('search finds songs, artists and chats', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'کتاب', artist: 'Raha'),
        song(2, title: 'Rain', artist: 'Kian'),
      ],
    );
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    await type('كتاب');
    expect(find.text('کتاب'), findsOneWidget);
    expect(find.text('Rain'), findsNothing);
    await type('raha');
    expect(find.text('Artists'), findsNWidgets(2));
    await type('night');
    expect(find.text('Night Tapes'), findsOneWidget);
    await type('xyz');
    expect(find.text('No matches in your music.'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('5,000 songs build only what is on screen', (tester) async {
    await show(tester, songs: [for (var i = 0; i < 5000; i++) song(i)]);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    expect(find.text('Song 4999'), findsOneWidget);
    expect(find.byType(SongRow).evaluate().length, lessThan(40));
    for (var i = 0; i < 6; i++) {
      await tester.fling(
        find.byType(CustomScrollView).last,
        const Offset(0, -500),
        9000,
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Song 4999'), findsNothing);
    expect(find.byType(SongRow).evaluate().length, lessThan(40));
    await leave(tester);
  });

  for (final (name, text, size, brightness) in [
    ('small phone', 1.0, const Size(320, 568), Brightness.light),
    ('large text', 2.0, const Size(390, 844), Brightness.dark),
  ]) {
    testWidgets('everything fits: $name', (tester) async {
      await show(
        tester,
        text: text,
        size: size,
        brightness: brightness,
        songs: [
          for (var i = 0; i < 9; i++)
            song(
              i,
              title: 'A song with quite a long name $i',
              artist: 'An artist with a long name',
            ),
        ],
      );
      await tester.runAsync(() => library.played(song(2)));
      await tester.runAsync(() => library.addPlaylist('A long playlist name'));
      await tester.pumpAndSettle();
      for (final name in ['Chats', 'Search', 'Library', 'Home']) {
        await tester.tap(tab(name));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
      }
      await openChat(tester);
      expect(tester.takeException(), isNull, reason: 'chat page');
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SongRow).first, warnIfMissed: false);
      await wait(tester);
      expect(tester.takeException(), isNull, reason: 'small player');
      await tester.tap(find.byTooltip('Next').last, warnIfMissed: false);
      await tester.drag(
        find.byTooltip('Next').last,
        const Offset(0, -500),
        warnIfMissed: false,
      );
      await wait(tester);
      expect(find.byTooltip('Close the player'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'player');
      await leave(tester);
    });
  }

  testWidgets('the ways into the library are tiles beside each other', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    final liked = tester.getTopLeft(find.text('Liked songs'));
    final saved = tester.getTopLeft(find.text('Downloads'));
    expect(liked.dy, saved.dy);
    expect(saved.dx, greaterThan(195));
    expect(find.text('5 songs'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the clock stays readable on a chat picture', (tester) async {
    await show(tester, brightness: Brightness.light);
    await openChat(tester);
    final bar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
    expect(bar.systemOverlayStyle?.statusBarBrightness, Brightness.dark);
    await leave(tester);
  });

  testWidgets('a list is downloaded, and one song taken off again', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await pick(tester, 'Download all');
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.byIcon(Icons.downloading_rounded), findsNWidgets(5));
    await tester.longPress(find.text('Song 3'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Waiting to download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Waiting to download'));
    await tester.pump();
    await tester.runAsync(() => downloads.ready);
    await tester.pumpAndSettle();
    expect(find.text('Download'), findsOneWidget);
    Navigator.of(tester.element(find.text('Download'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.text('Song 4'), findsOneWidget);
    expect(find.text('Song 3'), findsNothing);
    expect(find.textContaining('4 songs waiting'), findsOneWidget);
    await pick(tester, 'Remove all downloads');
    await tester.tap(find.text('Remove all'));
    await tester.pump();
    await tester.runAsync(() => downloads.ready);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.textContaining('play without internet'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a long list asks before it is downloaded', (tester) async {
    await show(tester, songs: [for (var i = 0; i < 30; i++) song(i)]);
    await openChat(tester);
    await pick(tester, 'Download all');
    expect(find.text('Download 30 songs?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.downloading_rounded), findsNothing);
    await leave(tester);
  });

  testWidgets('the small player changes songs and can be put away', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    final player = smallCover();
    await tester.fling(player, const Offset(-200, 0), 1000);
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 3');
    await tester.fling(player, const Offset(0, 60), 1000);
    await wait(tester);
    expect(audio.mediaItem.value, isNull);
    await tester.tap(find.text('Undo'));
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 3');
    expect(queued(), hasLength(5));
    await leave(tester);
  });

  testWidgets('the small player loads, stops and goes back', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 2').first);
    await wait(tester);
    Finder inBar(Finder what) =>
        find.descendant(of: find.byType(MiniPlayer), matching: what);
    expect(inBar(find.text('Loading')), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(inBar(find.text('Slow connection')), findsOneWidget);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byType(MiniPlayer)) + const Offset(90, 30),
    );
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump();
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PlayerLift),
        matching: find.text('Slow connection'),
      ),
      findsOneWidget,
    );
    await finger.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    await tester.tap(inBar(find.byTooltip('Previous')));
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 3');
    expect(inBar(find.text('Loading')), findsOneWidget);
    await tester.tap(inBar(find.byTooltip('Cancel loading')));
    await wait(tester);
    expect(inBar(find.text('Stopped, press play')), findsOneWidget);
    await tester.tap(inBar(find.byTooltip('Play')));
    await wait(tester);
    expect(inBar(find.byTooltip('Cancel loading')), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a download is started and cancelled in the small player', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 2').first);
    await wait(tester);
    final player = find.byType(MiniPlayer);
    Future<void> press(String name) async {
      await tester.tap(
        find.descendant(of: player, matching: find.byTooltip(name)),
      );
      await tester.pump();
      await tester.runAsync(() => downloads.ready);
      await wait(tester);
    }

    await press('Download');
    await press('Cancel download');
    expect(
      find.descendant(of: player, matching: find.byTooltip('Download')),
      findsOneWidget,
    );
    expect(audio.mediaItem.value?.title, 'Song 2');
    await leave(tester);
  });

  testWidgets('a download says when it needs a connection', (tester) async {
    await show(tester);
    session.change(
      (s) => s.copyWith(connection: 'connectionStateWaitingForNetwork'),
    );
    await openChat(tester);
    await tester.tap(find.text('Song 2').first);
    await wait(tester);
    Future<void> press(String name) async {
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.byTooltip(name),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => downloads.ready);
      await wait(tester);
    }

    final waits = find.text('It downloads once you\'re connected.');
    await press('Download');
    expect(waits, findsOneWidget);
    await press('Cancel download');
    await tester.pump(const Duration(seconds: 10));
    await wait(tester);
    session.change((s) => s.copyWith(connection: 'connectionStateReady'));
    await press('Download');
    expect(waits, findsNothing);
    await leave(tester);
  });

  testWidgets('the small player folds while a list is read', (tester) async {
    await show(tester, songs: [for (var i = 0; i < 60; i++) song(i)]);
    await openChat(tester);
    await tester.tap(find.text('Song 59').first);
    await wait(tester);
    double height() => tester.getSize(find.byType(MiniPlayer)).height;
    final open = height();
    final list = find.byType(CustomScrollView).last;
    await tester.drag(list, const Offset(0, -300));
    await wait(tester);
    expect(height(), lessThan(open - 30));
    expect(find.byType(SpeedButton), findsNothing);
    await tester.drag(list, const Offset(0, 80));
    await wait(tester);
    expect(height(), open);
    await tester.drag(list, const Offset(0, -300));
    await wait(tester);
    await tester.tap(tab('Library'));
    await wait(tester);
    expect(height(), open);
    await leave(tester);
  });

  testWidgets('the small player opens when a list gets short', (tester) async {
    await show(tester);
    await library.save(
      [for (var i = 10; i < 40; i++) song(1, chat: i)],
      chats: [
        for (var i = 10; i < 40; i++) Chat(i, 'C$i', kind: ChatKind.channel),
      ],
    );
    await library.save([song(1, chat: 2)]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    await tester.tap(tab('Chats'));
    await wait(tester);
    final open = tester.getSize(find.byType(MiniPlayer)).height;
    final row = find.textContaining(RegExp(r'^C\d+$')).hitTestable();
    await tester.drag(row.first, const Offset(0, -45));
    await wait(tester);
    expect(tester.getSize(find.byType(MiniPlayer)).height, lessThan(open - 30));
    await tester.tap(find.text('Groups').hitTestable());
    await wait(tester);
    expect(row, findsNothing);
    expect(tester.getSize(find.byType(MiniPlayer)).height, open);
    await leave(tester);
  });

  testWidgets('a phone turned with the player open finds a low one below', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    double height() => tester.getSize(find.byType(MiniPlayer)).height;
    final tall = height();
    await tester.tap(smallCover());
    await wait(tester);
    tester.view.physicalSize = const Size(844, 390) * 2;
    await wait(tester);
    expect(height(), lessThan(tall - 30));
    await leave(tester);
  });

  group('one of your chats that nobody looked at yet', () {
    const quiet = Chat(9, 'Quiet Corner', kind: ChatKind.group);

    Future<void> open(WidgetTester tester, String name) async {
      await show(tester);
      await library.save([], chats: const [quiet]);
      client.history[9] = {
        0: (
          songs: [song(1, chat: 9, title: 'Found Late', unique: 'late')],
          next: 0,
          total: 1,
        ),
      };
      await tester.tap(tab(name));
      await tester.pumpAndSettle();
      expect(find.text('Quiet Corner'), findsNothing);
      await tester.enterText(find.byType(TextField).hitTestable(), 'quiet');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
    }

    for (final name in ['Search', 'Chats']) {
      testWidgets('is found in $name, and gets its songs when it opens', (
        tester,
      ) async {
        await open(tester, name);
        await tester.tap(find.text('Quiet Corner').hitTestable());
        await wait(tester);
        await tester.pumpAndSettle();
        expect(find.text('Join group'), findsNothing);
        expect(find.byType(SongPage), findsOneWidget);
        expect(find.text('Found Late'), findsWidgets);
        await leave(tester);
      });
    }

    testWidgets('is found in its folder, also from the archive', (
      tester,
    ) async {
      await show(tester);
      await library.save([], chats: const [quiet]);
      await library.saveArchive([9]);
      await library.saveFolders([
        (id: 5, name: 'Evening', chats: [1, 9]),
      ]);
      await tester.tap(tab('Chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Evening').hitTestable());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).hitTestable(), 'quiet');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(find.text('Quiet Corner').hitTestable(), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a friend you play from still opens with their profile', (
      tester,
    ) async {
      const friend = Chat(77, 'Sara', kind: ChatKind.person);
      await show(tester);
      await library.save([], chats: const [friend]);
      tester.state<ShellState>(find.byType(Shell)).openChat(friend);
      await wait(tester);
      expect(find.byType(FarPage), findsOneWidget);
      await leave(tester);
    });

    testWidgets('is not there when it is archived and hidden', (tester) async {
      await show(tester);
      await library.save([], chats: const [quiet]);
      await library.saveArchive([9]);
      expect(await tester.runAsync(() => library.waiting().first), isEmpty);
      await leave(tester);
    });
  });

  testWidgets('a tablet has the tabs beside the page', (tester) async {
    await show(tester, size: const Size(800, 1280));
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    final rail = [
      for (final name in ['Home', 'Chats', 'Search', 'Library'])
        tester.getCenter(tab(name)),
    ];
    expect({for (final at in rail) at.dx}, hasLength(1));
    expect(rail.first.dx, lessThan(92));
    await tester.tap(tab('Chats'));
    await wait(tester);
    expect(
      tester.getTopLeft(find.text('Night Tapes').last).dx,
      greaterThan(92),
    );
    await tester.tap(smallCover());
    await wait(tester);
    expect(tester.getTopLeft(find.byType(FullPlayer)), Offset.zero);
    await leave(tester);
  });

  testWidgets('the keyboard leaves room for the tabs of a tablet', (
    tester,
  ) async {
    await show(tester, size: const Size(1024, 600));
    final before = tester.getCenter(tab('Home'));
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getCenter(tab('Home')), before);
    await tester.ensureVisible(tab('Library'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(tab('Library')).dy, lessThan(600 - 300));
    await leave(tester);
  });

  testWidgets('a tablet has more playlists in a row', (tester) async {
    await show(tester, size: const Size(800, 1280));
    for (final name in ['One', 'Two', 'Three']) {
      await library.addPlaylist(name);
    }
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    expect({
      for (final name in ['One', 'Two', 'Three'])
        tester.getTopLeft(find.text(name)).dy,
    }, hasLength(1));
    await leave(tester);
  });

  testWidgets('the small player can stay at one row', (tester) async {
    await show(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    double height() => tester.getSize(find.byType(MiniPlayer)).height;
    final tall = height();
    final box = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    unawaited(box.read(settingsProvider.notifier).set('oneRow', true));
    await wait(tester);
    expect(height(), lessThan(tall - 30));
    await leave(tester);
  });

  testWidgets('a like can be felt', (tester) async {
    final felt = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await show(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    await tester.tap(smallCover());
    await wait(tester);
    await tester.tap(find.byTooltip('Like').hitTestable().first);
    await wait(tester);
    expect(felt, ['HapticFeedbackType.lightImpact']);
    await leave(tester);
  });

  testWidgets('a chat keeps its speed', (tester) async {
    await show(tester, songs: [song(1), song(2, chat: 2)]);
    final box = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    double? saved(int chat) => savedSpeed(box.read(settingsProvider), chat);
    audio.speedOf = (song) => saved(song.chatId);
    await openChat(tester);
    await tester.tap(find.text('Song 1').first);
    await wait(tester);
    await tester.tap(find.text('1×'));
    await wait(tester);
    await tester.tap(find.text('1.5×'));
    await wait(tester);
    await tester.tap(find.text('Remember for this chat'));
    await wait(tester);
    expect((saved(1), audio.usualSpeed), (1.5, 1));
    await tester.tap(find.text('2×'));
    await wait(tester);
    expect((saved(1), audio.speed.value, audio.usualSpeed), (2, 2, 1));
    await tester.tap(find.text('Remember for this chat'));
    await wait(tester);
    expect((saved(1), audio.speed.value, audio.usualSpeed), (null, 2, 2));
    await leave(tester);
  });

  testWidgets('shuffle stays on when another song is tapped', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Shuffle'));
    await wait(tester);
    expect(audio.playQueue.value.shuffled, isTrue);
    await tester.tap(find.text('Song 2').first);
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 2');
    expect(audio.playQueue.value.shuffled, isTrue);
    expect(queued().toSet(), hasLength(5));
    await leave(tester);
  });

  testWidgets('the search field stays while the results scroll', (
    tester,
  ) async {
    await show(tester, songs: [for (var i = 0; i < 80; i++) song(i)]);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).hitTestable();
    await tester.enterText(field, 'song');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Pill, 'Songs'));
    await tester.pumpAndSettle();
    final page = find.byType(CustomScrollView).hitTestable();
    await tester.drag(page, const Offset(0, -1500));
    await tester.pumpAndSettle();
    double at() => Scrollable.of(
      tester.element(find.byType(SongRow).hitTestable().first),
    ).position.pixels;
    final down = at();
    expect(down, greaterThan(1000));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(at(), down);
    final top = tester.getTopLeft(field);
    await tester.enterText(field, 'song 71');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(at(), lessThan(100));
    expect(find.text('Song 71').hitTestable(), findsWidgets);
    expect(tester.getTopLeft(field), top);
    await leave(tester);
  });

  testWidgets('a list can be searched from far down', (tester) async {
    await show(tester, songs: [for (var i = 0; i < 80; i++) song(i)]);
    await openChat(tester);
    await tester.drag(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search in this list').hitTestable());
    await tester.pumpAndSettle();
    final field = find.byType(TextField).hitTestable();
    await tester.enterText(field, 'song 33');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Song 33').hitTestable(), findsWidgets);
    expect(field, findsOneWidget);
    await leave(tester);
  });

  testWidgets('a second tap on a tab goes back to its top', (tester) async {
    await show(tester, songs: [for (var i = 0; i < 80; i++) song(i)]);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).hitTestable(), 'song');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Pill, 'Songs'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -1500),
    );
    await tester.pumpAndSettle();
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    final row = tester.element(find.byType(SongRow).hitTestable().first);
    expect(Scrollable.of(row).position.pixels, 0);
    await leave(tester);
  });

  testWidgets('the player grows out of the small one, with its cover', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    Finder cover(Type player) => find
        .descendant(of: find.byType(player), matching: find.byType(SongArt))
        .first;
    final small = tester.getRect(cover(MiniPlayer));
    bool hidden(Type player) =>
        tester
            .widget<Opacity>(
              find
                  .ancestor(of: cover(player), matching: find.byType(Opacity))
                  .first,
            )
            .opacity ==
        0;
    await tester.tap(smallCover());
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final flying = find
        .descendant(of: find.byType(PlayerLift), matching: find.byType(SongArt))
        .last;
    final box = tester.renderObject<RenderBox>(flying);
    final now = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    expect(now.width, greaterThan(small.width));
    expect(now.top, lessThan(small.top));
    expect((hidden(MiniPlayer), hidden(FullPlayer)), (true, true));
    await wait(tester);
    expect(tester.getTopLeft(find.byType(FullPlayer)), Offset.zero);
    expect((hidden(MiniPlayer), hidden(FullPlayer)), (false, false));
    final big = tester.getRect(cover(FullPlayer));
    expect(now.width, lessThan(big.width));
    await leave(tester);
  });

  testWidgets('what is in the small player goes up with it and fades', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    final from = tester.getTopLeft(find.byType(MiniPlayer));
    final card = tester.getRect(find.byType(MiniFace));
    final finger = await tester.startGesture(from + const Offset(90, 30));
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -30));
    await tester.pump();
    await tester.pump();
    expect(
      TickerMode.valuesOf(
        tester.element(
          find
              .descendant(
                of: find.byType(MiniPlayer),
                matching: find.byType(MiniFace),
              )
              .first,
        ),
      ).enabled,
      isFalse,
    );
    final copy = find.descendant(
      of: find.byType(PlayerLift),
      matching: find.byType(MiniFace),
    );
    final box = tester.renderObject<RenderBox>(copy);
    final top = box.localToGlobal(Offset.zero).dy;
    expect(top, lessThan(card.top - 20));
    expect(top, closeTo(tester.getTopLeft(find.byType(FullPlayer)).dy, 1));
    expect(box.size.height, closeTo(card.height, 1));
    double seen(String text) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.descendant(of: copy, matching: find.text(text)),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    final title = seen('Song 4'), time = seen('0:00');
    expect(title, greaterThan(time));
    expect(
      tester
          .widget<Visibility>(
            find.descendant(
              of: find.byType(MiniPlayer),
              matching: find.byType(Visibility),
            ),
          )
          .visible,
      isFalse,
    );
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(seen('Song 4'), 0);
    await finger.moveBy(const Offset(0, 260));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    expect(copy, findsNothing);
    expect(tester.getRect(find.byType(MiniFace)), card);
    await leave(tester);
  });

  testWidgets('buttons that faded are not read out', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    int next() => find.semantics
        .byPredicate((node) => node.tooltip == 'Next')
        .evaluate()
        .length;
    expect(next(), 1);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byType(MiniPlayer)) + const Offset(90, 30),
    );
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    await tester.pump();
    expect(next(), 0);
    await finger.moveBy(const Offset(0, 260));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    expect(find.byType(FullPlayer), findsNothing);
    expect(next(), 1);
    semantics.dispose();
    await leave(tester);
  });

  testWidgets('the lower buttons are not read out once they faded', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    int speed() => find.semantics
        .byPredicate((node) => node.label.startsWith('Speed'))
        .evaluate()
        .length;
    expect(speed(), 1);
    final player = tester.getRect(find.byType(MiniFace));
    final finger = await tester.startGesture(
      player.topLeft + const Offset(90, 30),
    );
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(Offset(0, -player.top * .13));
    await tester.pump();
    await tester.pump();
    expect(find.byType(PlayerLift), findsOneWidget);
    expect(speed(), 0);
    await finger.moveBy(Offset(0, player.top * .13));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    expect(speed(), 1);
    semantics.dispose();
    await leave(tester);
  });

  testWidgets('a song gets slow while a finger holds the player', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    final finger = await tester.startGesture(
      tester.getTopLeft(find.byType(MiniPlayer)) + const Offset(90, 30),
    );
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump();
    await tester.pump();
    Finder copy(String text) =>
        find.descendant(of: find.byType(PlayerLift), matching: find.text(text));
    expect(copy('Loading'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump();
    expect(copy('Slow connection'), findsOneWidget);
    unawaited(audio.skipToNext());
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 3');
    expect(copy('Loading'), findsOneWidget);
    await finger.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    await leave(tester);
  });

  testWidgets('a short player scrolls from its cover, too', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    tester.view.physicalSize = const Size(844, 390) * 2;
    await wait(tester);
    await tester.tap(smallCover());
    await wait(tester);
    final cover = find
        .descendant(of: find.byType(FullPlayer), matching: find.byType(SongArt))
        .first;
    double top() => tester.getTopLeft(cover).dy;
    final start = top();
    await tester.drag(cover, const Offset(0, -90));
    await wait(tester);
    final up = top();
    expect(up, lessThan(start - 50));
    await tester.dragFrom(
      tester.getRect(cover).bottomCenter - const Offset(0, 8),
      const Offset(0, 40),
    );
    await wait(tester);
    expect(find.byType(FullPlayer), findsOneWidget);
    expect(top(), greaterThan(up + 10));
    await tester.drag(cover, const Offset(0, -90));
    await wait(tester);
    final finger = await tester.startGesture(
      tester.getRect(cover).bottomCenter - const Offset(0, 8),
    );
    for (var i = 1; i < 5; i++) {
      await finger.moveBy(
        Offset(0, i < 4 ? 12 : 200),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    await finger.up(timeStamp: const Duration(milliseconds: 42));
    await wait(tester);
    expect(find.byType(FullPlayer), findsOneWidget);
    expect(top(), start);
    await tester.drag(cover, const Offset(0, -40));
    await wait(tester);
    await tester.timedDragFrom(
      tester.getRect(cover).bottomCenter - const Offset(0, 8),
      const Offset(0, 330),
      const Duration(milliseconds: 400),
    );
    await wait(tester);
    expect(find.byType(FullPlayer), findsNothing);
    await leave(tester);
  });

  testWidgets('a cover that was scrolled away stays in the player', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    tester.view.physicalSize = const Size(844, 390) * 2;
    await wait(tester);
    await tester.tap(smallCover());
    await wait(tester);
    await tester.drag(
      find.descendant(
        of: find.byType(FullPlayer),
        matching: find.byType(SingleChildScrollView),
      ),
      const Offset(0, -300),
    );
    await wait(tester);
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final flying = find
        .descendant(of: find.byType(PlayerLift), matching: find.byType(SongArt))
        .last;
    Rect at(Finder what, [Rect? part]) {
      final box = tester.renderObject<RenderBox>(what);
      return MatrixUtils.transformRect(
        box.getTransformTo(null),
        part ?? Offset.zero & box.size,
      );
    }

    final player = tester.getTopLeft(find.byType(FullPlayer)).dy;
    expect(player, greaterThan(0));
    expect(at(flying).top, lessThan(player));
    final clip = find.ancestor(of: flying, matching: find.byType(ClipRect));
    final inside = tester
        .widget<ClipRect>(clip.first)
        .clipper!
        .getClip(tester.getSize(clip.first));
    expect(at(clip.first, inside).top, closeTo(player, 1));
    await wait(tester);
    await leave(tester);
  });

  testWidgets('the clock is dark on light pages and light on pictures', (
    tester,
  ) async {
    await show(tester, brightness: Brightness.light);
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    await openChat(tester);
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    await leave(tester);
  });

  testWidgets('the player follows the finger and can be let go', (
    tester,
  ) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    final from = tester.getTopLeft(find.byType(MiniPlayer));
    final finger = await tester.startGesture(from + const Offset(90, 30));
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    final at = tester.getTopLeft(find.byType(FullPlayer)).dy;
    await finger.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(FullPlayer)).dy, closeTo(at - 50, 1));
    await finger.moveBy(const Offset(0, 200));
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await wait(tester);
    expect(find.byType(FullPlayer), findsNothing);
    await leave(tester);
  });

  testWidgets('the artist in the player opens their songs', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.text('Song 4').first);
    await wait(tester);
    await tester.tap(smallCover());
    await wait(tester);
    await tester.tap(
      find.descendant(of: find.byType(FullPlayer), matching: find.text('Raha')),
    );
    await wait(tester);
    await wait(tester);
    expect(
      tester.widget<SongPage>(find.byType(SongPage).last).within.artist,
      'Raha',
    );
    await leave(tester);
  });

  testWidgets('a folder shows its chats and all their songs', (tester) async {
    await show(tester);
    await library.save(
      [song(50, chat: 2, title: 'Pine')],
      chats: const [Chat(2, 'Friends', kind: ChatKind.group)],
    );
    await library.saveFolders([
      (id: 7, name: 'Music', chats: [2]),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Night Tapes'), findsOneWidget);
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    expect(find.text('Friends'), findsOneWidget);
    expect(find.text('Night Tapes'), findsNothing);
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    expect(find.text('Pine'), findsWidgets);
    expect(find.text('Song 1'), findsNothing);
    await tester.pageBack();
    await library.saveFolders([]);
    await tester.pumpAndSettle();
    expect(find.text('Night Tapes'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('songs of a playlist are dragged into place', (tester) async {
    await show(tester);
    final id = await library.addPlaylist('Focus');
    for (final i in [1, 2, 3]) {
      await library.addTo(id, song(i));
    }
    await tester.pumpAndSettle();
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Focus'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Focus'));
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();
    await pick(tester, 'Change order');
    final handles = find.byIcon(Icons.drag_handle_rounded);
    final drag = await tester.startGesture(tester.getCenter(handles.first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, 16));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from this playlist').first);
    await tester.pumpAndSettle();
    final now = await library.page(
      within: Within(playlist: id),
      order: SongOrder.mine,
    );
    expect([for (final song in now) song.messageId], [3, 1]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final back = await library.page(
      within: Within(playlist: id),
      order: SongOrder.mine,
    );
    expect([for (final song in back) song.messageId], [2, 3, 1]);
    await leave(tester);
  });

  group('a chat with more songs than the phone keeps', () {
    /// The phone has songs 141 to 200, and Telegram has all 200.
    Future<void> part(WidgetTester tester) async {
      await show(
        tester,
        fill: (library) async {
          const chat = Chat(1, 'Night Tapes', kind: ChatKind.channel);
          await library.save(const [], chats: const [chat]);
          await library.save(
            [for (var i = 141; i <= 200; i++) song(i)],
            history: (chat: 1, from: 0, older: 141, total: 200),
          );
        },
      );
      client.history[1] = {
        141: (
          songs: [for (var i = 140; i > 40; i--) song(i)],
          next: 41,
          total: 200,
        ),
        41: (
          songs: [for (var i = 40; i > 0; i--) song(i)],
          next: 0,
          total: 200,
        ),
      };
    }

    Future<void> down(WidgetTester tester, String title) async {
      for (var i = 0; i < 60 && find.text(title).evaluate().isEmpty; i++) {
        await tester.drag(
          find.byType(SongRow).hitTestable().first,
          const Offset(0, -500),
        );
        await wait(tester);
      }
    }

    testWidgets('says how many Telegram has, and goes on with them', (
      tester,
    ) async {
      await part(tester);
      await openChat(tester);
      expect(find.textContaining('200 songs'), findsOneWidget);
      await down(tester, 'Song 1');
      expect(find.text('Song 1'), findsOneWidget);
      expect(client.log, contains('history 1 41'));
      expect(find.bySemanticsLabel('Loading older songs'), findsNothing);
      await leave(tester);
    });

    testWidgets('says when the older ones do not come, and asks again', (
      tester,
    ) async {
      await part(tester);
      final answer = client.history[1]![141]!;
      client.history[1]![141] = const Problem('Telegram did not answer.');
      await openChat(tester);
      await down(tester, 'Try again');
      expect(find.text('Try again'), findsOneWidget);
      client.history[1]![141] = answer;
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await wait(tester);
      await down(tester, 'Song 140');
      expect(find.text('Song 140'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('can have all of them on the phone', (tester) async {
      await part(tester);
      await openChat(tester);
      await tester.tap(find.byTooltip('More').hitTestable().last);
      await tester.pumpAndSettle();
      expect(find.textContaining('60 of 200 songs'), findsOneWidget);
      await tester.tap(find.text('Keep all songs in the list'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect((await library.depthNow(1))?.keepAll, isTrue);
      await leave(tester);
    });

    testWidgets('says that another order is only of those on the phone', (
      tester,
    ) async {
      await part(tester);
      await openChat(tester);
      await pick(tester, 'Sort by');
      await tester.tap(find.text('Most viewed'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Only the 60 songs on this phone are sorted'),
        findsOneWidget,
      );
      await leave(tester);
    });
  });

  testWidgets('a small chat has no switch to keep it all', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.byTooltip('More').hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.text('Download all'), findsOneWidget);
    expect(find.text('Keep all songs in the list'), findsNothing);
    await leave(tester);
  });

  testWidgets('a list is sorted from its menu', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'Bloom', fame: (views: 9, reactions: 0, emoji: '')),
        song(2, title: 'Afterglow'),
      ],
    );
    double y(String title) => tester.getTopLeft(find.text(title).last).dy;
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All songs'));
    await tester.pumpAndSettle();
    expect(y('Afterglow'), lessThan(y('Bloom')));
    await pick(tester, 'Sort by');
    await tester.tap(find.text('Most viewed'));
    await tester.pumpAndSettle();
    expect(y('Bloom'), lessThan(y('Afterglow')));
    await tester.tap(find.byTooltip('More').hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.text('Most viewed'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a song shows its views and reactions', (tester) async {
    await show(
      tester,
      songs: [song(1, fame: (views: 12400, reactions: 412, emoji: '🔥'))],
      text: 1.6,
      size: const Size(320, 568),
    );
    expect(find.text('12.4K'), findsWidgets);
    expect(find.text('🔥 412'), findsWidgets);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  double titleOf(WidgetTester tester, String name) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: name == 'Home' ? find.byType(GramixName) : find.text(name).first,
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  testWidgets('the title of a tab gives way to the connection', (tester) async {
    await show(tester);
    const words = [
      'Connecting…',
      'Connecting to proxy…',
      'Updating…',
      'Waiting for network…',
    ];
    for (final (connection, text) in const [
      ('connectionStateConnecting', 'Connecting…'),
      ('connectionStateConnectingToProxy', 'Connecting to proxy…'),
      ('connectionStateUpdating', 'Updating…'),
      ('connectionStateWaitingForNetwork', 'Waiting for network…'),
      ('connectionStateReady', null),
    ]) {
      session.change((s) => s.copyWith(connection: connection));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      for (final name in ['Home', 'Chats', 'Search', 'Library']) {
        await tester.tap(tab(name));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        for (final word in words) {
          expect(
            find.text(word),
            word == text ? findsOneWidget : findsNothing,
            reason: '$word on $name, $connection',
          );
        }
        expect(titleOf(tester, name), text == null ? 1 : 0, reason: name);
      }
    }
    await leave(tester);
  });

  testWidgets('a short break leaves the title alone', (tester) async {
    await show(tester);
    session.change((s) => s.copyWith(connection: 'connectionStateConnecting'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    session.change((s) => s.copyWith(connection: 'connectionStateReady'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connecting…'), findsNothing);
    expect(titleOf(tester, 'Home'), 1);
    await leave(tester);
  });

  testWidgets('one break after another is a long one', (tester) async {
    await show(tester);
    for (final name in ['Connecting', 'Updating', 'Connecting']) {
      session.change((s) => s.copyWith(connection: 'connectionState$name'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Connecting…'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a word that is leaving can not be tapped or a title read out', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    session.change((s) => s.copyWith(connection: 'connectionStateConnecting'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.semantics.byLabel('Gramix'), findsNothing);
    final at = tester.getCenter(find.text('Connecting…'));
    session.change((s) => s.copyWith(connection: 'connectionStateReady'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.byType(ProxyPage), findsNothing);
    expect(find.semantics.byLabel('Gramix'), findsOne);
    semantics.dispose();
    await leave(tester);
  });

  testWidgets('a tap on the title while it connects opens the connection', (
    tester,
  ) async {
    await show(tester);
    session.change((s) => s.copyWith(connection: 'connectionStateConnecting'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Connecting…'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProxyPage), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the connection log can be copied', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await show(tester);
    session.change((s) => s.copyWith(connection: 'connectionStateConnecting'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Connecting…'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final row = find.text('Connection log');
    await tester.scrollUntilVisible(row, 200);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Nothing went wrong yet.'), findsOneWidget);
    final log = ProviderScope.containerOf(
      tester.element(find.byType(LogPage)),
    ).read(eventLogProvider);
    log
      ..add('opens')
      ..add('stuck, connects again');
    await tester.pump();
    expect(find.textContaining('stuck, connects again'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump(const Duration(seconds: 3));
    expect(copied, log.lines.join('\n'));
    expect(copied!.split('\n'), hasLength(2));
    await leave(tester);
  });

  testWidgets('the status fits in place of large titles', (tester) async {
    await show(tester, text: 2, size: const Size(320, 568));
    for (final name in ['Home', 'Chats', 'Search', 'Library']) {
      await tester.tap(tab(name));
      await tester.pumpAndSettle();
      final title = find.ancestor(
        of: find.byType(ConnectionTitle),
        matching: name == 'Home'
            ? find.byType(SizedBox)
            : find.byType(TabTitle),
      );
      final before = tester.getRect(title.first);
      session.change(
        (s) => s.copyWith(connection: 'connectionStateConnectingToProxy'),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: name);
      expect(
        tester.getRect(find.text('Connecting to proxy…')).right,
        lessThanOrEqualTo(320),
      );
      expect(tester.getRect(title.first), before, reason: name);
      session.change((s) => s.copyWith(connection: 'connectionStateReady'));
      await tester.pumpAndSettle();
    }
    await leave(tester);
  });

  testWidgets('captions and comments are off until they are turned on', (
    tester,
  ) async {
    const channel = -1000000000005;
    await show(tester, songs: [song(1, chat: channel)]);
    client.post = (
      parts: [
        (text: 'Best part at ', link: null, at: null),
        (text: '1:05', link: null, at: const Duration(seconds: 65)),
      ],
      views: 12400,
      comments: 38,
      open: true,
      reactions: [(emoji: '🔥', count: 7, mine: false, plain: true)],
    );
    await library.save(const [], chats: const [Chat(channel, 'Tapes')]);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    Future<void> open() async {
      await tester.tap(tab('Chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tapes').last);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Song 1'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('12.4K'), findsOneWidget);
    expect(find.text('🔥 7'), findsOneWidget);
    expect(find.textContaining('Best part'), findsNothing);
    expect(find.text('38 comments'), findsNothing);
    Navigator.of(tester.element(find.text('12.4K'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Look'));
    await tester.tap(find.text('Look'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Captions and comments'));
    await tester.pumpAndSettle();
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Song 1'));
    await tester.pumpAndSettle();
    expect(find.text('38 comments'), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('1:05'));
    await wait(tester);
    expect(audio.mediaItem.value?.title, 'Song 1');
    expect(audio.position.inSeconds, 65);
    await leave(tester);
  });

  testWidgets('another account sees nothing of the one before', (tester) async {
    await show(tester);
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    expect(scope.read(chatsProvider).value, isNotEmpty);
    final other = Library(LibraryDb(NativeDatabase.memory()));
    session.change(
      (s) => SessionState(
        stage: SessionStage.ready,
        library: LibrarySync(other, busy: () => false, downloads: downloads),
      ),
    );
    expect(scope.read(chatsProvider).value, isNull);
    expect(scope.read(recentProvider).value, isNull);
    await tester.pumpAndSettle();
    expect(scope.read(chatsProvider).value, isEmpty);
    await leave(tester);
    await other.close();
  });

  testWidgets('no sheet stays over the login page', (tester) async {
    await show(tester, home: const Home());
    await openChat(tester);
    await tester.longPress(find.text('Song 3'));
    await tester.pumpAndSettle();
    expect(find.text('Add to playlist'), findsOneWidget);
    session.change((_) => const SessionState(stage: SessionStage.signedOut));
    await tester.pumpAndSettle();
    expect(find.text('Add to playlist'), findsNothing);
    expect(find.byTooltip('Try the player offline'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('play takes only what the search found', (tester) async {
    await show(tester);
    await openChat(tester);
    await tester.tap(find.byTooltip('Search in this list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Song 3');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play'));
    await wait(tester);
    expect(queued(), ['Song 3']);
    await leave(tester);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings').last);
    await tester.pumpAndSettle();
  }

  testWidgets('likes and playlists can be backed up and restored', (
    tester,
  ) async {
    await show(tester);
    await openSettings(tester);
    await tester.tap(find.text('Songs').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Restore'));
    await tester.tap(find.text('Back up'));
    await wait(tester);
    expect(session.backups, 1);
    expect(find.text('Saved in your Saved Messages'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await wait(tester);
    expect(find.textContaining('no backup'), findsOneWidget);
    session.backup = (
      date: DateTime(2026, 12, 30).millisecondsSinceEpoch ~/ 1000,
      kept: {
        'likes': [1, 2],
        'playlists': [1],
      },
    );
    await tester.tap(find.text('Restore'));
    await wait(tester);
    expect(find.textContaining('2 liked songs and 1 playlist'), findsOneWidget);
    expect(session.restored, isEmpty);
    await tester.tap(find.text('Restore').last);
    await wait(tester);
    expect(session.restored, hasLength(1));
    session.wrong = const Problem('No room.');
    await tester.tap(find.text('Back up'));
    await wait(tester);
    expect(find.text('No room.'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a sign out can back up first', (tester) async {
    await show(tester);
    await openSettings(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Back up and sign out'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.runAsync(() => library.like(song(1), true));
    await tester.pumpAndSettle();
    session.wrong = const Problem('No room.');
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up and sign out'));
    await wait(tester);
    expect((session.backups, session.out), (0, false));
    expect(find.text('No room.'), findsOneWidget);
    session.wrong = null;
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up and sign out'));
    await wait(tester);
    expect((session.backups, session.out), (1, true));
    await leave(tester);
  });

  testWidgets('nothing can be liked while a sign out backs up', (tester) async {
    await show(tester);
    await tester.runAsync(() => library.like(song(1), true));
    await openSettings(tester);
    session.sending = Completer();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up and sign out'));
    await wait(tester);
    expect(find.text('Sending your backup'), findsOneWidget);
    await tester.tapAt(const Offset(20, 100));
    await wait(tester);
    await tester.tap(find.text('Cancel'));
    await wait(tester);
    expect(find.text('Sending your backup'), findsNothing);
    session.sending!.complete();
    await wait(tester);
    expect((session.backups, session.out), (1, false));
    expect(find.text('Sign out'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a damaged library can still be signed out', (tester) async {
    await show(tester);
    final broken = _BrokenLibrary(LibraryDb(NativeDatabase.memory()));
    session.change(
      (s) => SessionState(
        stage: SessionStage.ready,
        connection: 'connectionStateReady',
        library: LibrarySync(broken, busy: () => false, downloads: downloads),
      ),
    );
    await tester.pumpAndSettle();
    await openSettings(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out').last);
    await wait(tester);
    expect(session.out, isTrue);
    await leave(tester);
    await broken.close();
  });

  Future<void> openConnection(WidgetTester tester) async {
    await tester.tap(tab('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connection'));
    await tester.pumpAndSettle();
  }

  testWidgets('the connection page tells an open account from a connection', (
    tester,
  ) async {
    await show(tester);
    session.change(
      (s) => s.copyWith(connection: 'connectionStateWaitingForNetwork'),
    );
    await openConnection(tester);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Offline'), findsOneWidget);
    session.change((s) => s.copyWith(connection: 'connectionStateReady'));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('connecting without the proxy that was removed asks first', (
    tester,
  ) async {
    await show(tester);
    session
      ..held = true
      ..change((s) => s.copyWith(stage: SessionStage.offline));
    await openConnection(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Connect without a proxy?'), findsOneWidget);
    await leave(tester);
  });

  Future<void> openQueue(WidgetTester tester) async {
    await show(tester);
    await tester.runAsync(() async {
      unawaited(
        audio.playAll([
          for (var i = 0; i < 4; i++) playable(() => client, song(i)),
        ]),
      );
      await pumpEventQueue();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          eventLogProvider.overrideWithValue(noFile),
          playbackProvider.overrideWithValue(audio),
          sessionProvider.overrideWith(
            () => ReadySession(
              client,
              LibrarySync(library, busy: () => false, downloads: downloads),
            ),
          ),
        ],
        child: MaterialApp(theme: gramixTheme(), home: QueuePage(audio)),
      ),
    );
    await wait(tester);
  }

  testWidgets('the queue can be cleared and jumped through', (tester) async {
    await openQueue(tester);
    expect(find.text('Song 3'), findsOneWidget);
    await tester.drag(find.text('Song 1'), const Offset(-500, 0));
    await wait(tester);
    await wait(tester);
    expect(queued(), ['Song 0', 'Song 2', 'Song 3']);
    await tester.tap(find.text('Clear'));
    await wait(tester);
    expect(queued(), ['Song 0']);
    expect(find.text('Nothing up next'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await wait(tester);
    expect(queued(), ['Song 0', 'Song 2', 'Song 3']);
    await tester.drag(find.text('Song 2'), const Offset(-500, 0));
    await wait(tester);
    await wait(tester);
    expect(find.text('Undo'), findsOneWidget);
    await audio.playNext(session.playableFrom(song(4)));
    await wait(tester);
    expect(find.text('Undo'), findsNothing);
    await leave(tester);
  });

  testWidgets('a search without a result fits a short queue', (tester) async {
    await openQueue(tester);
    tester.view.physicalSize = const Size(320, 568) * 2;
    tester.view.viewInsets = const FakeViewPadding(bottom: 520);
    await tester.tap(find.byTooltip('Search the queue'));
    await wait(tester);
    await tester.enterText(find.byType(TextField), 'nothing like it');
    await wait(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Clear search'));
    await wait(tester);
    await tester.tap(find.text('Clear search'));
    await wait(tester);
    expect(find.text('No matches'), findsNothing);
    await leave(tester);
  });

  testWidgets('the queue shows what you added apart from the list', (
    tester,
  ) async {
    await openQueue(tester);
    expect(find.text('Up next'), findsOneWidget);
    expect(find.text('Added by you'), findsNothing);
    await tester.runAsync(() async {
      await audio.addLast(playable(() => client, song(8, title: 'Pine')));
      await audio.addLast(playable(() => client, song(9, title: 'Moon')));
    });
    await wait(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Added by you'), lessThan(top('Pine')));
    expect(top('Pine'), lessThan(top('Moon')));
    expect(top('Moon'), lessThan(top('Rest of the list')));
    expect(top('Rest of the list'), lessThan(top('Song 1')));

    Future<void> drag(String text, double by) async {
      final handle = find.descendant(
        of: find.ancestor(
          of: find.text(text),
          matching: find.byType(Dismissible),
        ),
        matching: find.byIcon(Icons.drag_handle_rounded),
      );
      final finger = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(Offset(0, by / 10));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await wait(tester);
      await finger.up();
      await wait(tester);
    }

    List<String> waiting() => [
      for (final e in audio.playQueue.value.waiting) e.item.song.title,
    ];
    await drag('Song 1', top('Pine') - top('Song 1') - 10);
    expect(waiting(), ['Song 1', 'Pine', 'Moon']);
    await drag('Moon', top('Song 2') - top('Moon') + 10);
    expect(waiting(), ['Song 1', 'Pine']);
    expect(queued(), ['Song 0', 'Song 1', 'Pine', 'Song 2', 'Moon', 'Song 3']);

    await tester.tap(find.text('Clear').first);
    await wait(tester);
    expect(queued(), ['Song 0', 'Song 2', 'Moon', 'Song 3']);
    expect(find.text('Added by you'), findsNothing);
    await leave(tester);
  });

  testWidgets('a search in your likes goes on in the same order', (
    tester,
  ) async {
    await show(tester);
    for (final (at, i) in [3, 2, 1].indexed) {
      await library.like(song(i), true, at: at);
    }
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'song');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liked songs').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show songs'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SongRow).first);
    await wait(tester);
    expect(
      [for (final e in audio.playQueue.value.entries) e.item.song.messageId],
      [1, 2, 3],
    );
    await leave(tester);
  });

  testWidgets('the search can be narrowed down', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'Short wave', duration: 100),
        song(2, title: 'Long wave', duration: 4000),
        song(3, chat: 2, title: 'Other wave', duration: 5000),
      ],
    );
    await library.saveFolders([
      (id: 5, name: 'Mine', chats: [1]),
    ]);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Over 20 min'));
    await tester.tap(find.text('Mine').last);
    await tester.pump();
    await tester.tap(find.text('Show songs'));
    await tester.pumpAndSettle();
    expect(find.byType(SongRow), findsOneWidget);
    expect(find.text('Long wave'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'short');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No songs fit'), findsOneWidget);
    await tester.tap(find.text('Clear filters').last);
    await tester.pumpAndSettle();
    expect(find.text('Short wave'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('an open search follows what changes', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'Open wave'),
        song(2, chat: 2, title: 'Hidden wave'),
      ],
    );
    await library.saveArchive([2]);
    await library.hideArchive(false);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'wave');
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.text('Hidden wave').hitTestable(), findsOneWidget);
    await library.hideArchive(true);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Open wave').hitTestable(), findsOneWidget);
    expect(find.text('Hidden wave').hitTestable(), findsNothing);
    await leave(tester);
  });

  testWidgets('hiding the archive reaches a search that is scrolled', (
    tester,
  ) async {
    await show(
      tester,
      songs: [
        song(500, title: 'Open wave'),
        for (var i = 0; i < 60; i++) song(i, chat: 2, title: 'Hidden wave $i'),
      ],
    );
    await library.saveArchive([2]);
    await library.hideArchive(false);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Pill, 'Songs'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -1500),
    );
    await tester.pumpAndSettle();
    await library.hideArchive(true);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('Open wave').hitTestable(), findsOneWidget);
    expect(find.textContaining('Hidden wave').hitTestable(), findsNothing);
    await leave(tester);
  });

  testWidgets('a chat archived meanwhile leaves a search that is scrolled', (
    tester,
  ) async {
    await show(
      tester,
      songs: [
        song(500, title: 'Open wave'),
        for (var i = 0; i < 60; i++) song(i, chat: 2, title: 'Hidden wave $i'),
      ],
    );
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Pill, 'Songs'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -1500),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Hidden wave').hitTestable(), findsWidgets);
    await library.saveArchive([2]);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('Open wave').hitTestable(), findsOneWidget);
    expect(find.textContaining('Hidden wave').hitTestable(), findsNothing);
    await leave(tester);
  });

  testWidgets('a search that led to a song is kept', (tester) async {
    await show(tester);
    await tester.tap(tab('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsNothing);
    await tester.enterText(find.byType(TextField), 'song 3');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SongRow).first);
    await wait(tester);
    await tester.enterText(find.byType(TextField), '');
    await wait(tester);
    expect(find.text('Recent searches'), findsOneWidget);
    await tester.tap(find.widgetWithText(Pill, 'song 3'));
    await wait(tester);
    expect(find.text('Song 3').hitTestable(), findsWidgets);
    expect(find.text('Song 2'), findsNothing);
    await leave(tester);
  });

  testWidgets('archived chats are out of sight, but not gone', (tester) async {
    await show(
      tester,
      songs: [
        song(1, title: 'Open one'),
        song(2, chat: 2, title: 'Hidden one'),
      ],
    );
    expect(find.text('Hidden one'), findsOneWidget);
    await library.saveArchive([2]);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Hidden one'), findsNothing);
    expect(find.text('Open one'), findsOneWidget);
    await tester.tap(tab('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Friends'), findsNothing);
    await tester.tap(find.text('1 chat'));
    await tester.pumpAndSettle();
    expect(find.text('Night Tapes').hitTestable(), findsNothing);
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    expect(find.text('Hidden one').hitTestable(), findsOneWidget);

    await library.hideArchive(false);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Hidden one').hitTestable(), findsOneWidget);
    await leave(tester);
  });

  group('searching all of Telegram', () {
    const far = -1000000000007;
    Json audioPost(int id, String title) => {
      'id': id,
      'chat_id': far,
      'date': id,
      'content': {
        '@type': 'messageAudio',
        'audio': {
          'title': title,
          'duration': 60,
          'mime_type': 'audio/mpeg',
          'audio': {
            'id': id,
            'size': 9,
            'remote': {'id': 'r$id', 'unique_id': 'f$id'},
          },
        },
      },
    };

    Future<void> open(WidgetTester tester, {double text = 1}) async {
      await show(tester, text: text);
      client
        ..answers['searchPublicChats'] = ((_) => {
          'chat_ids': [far],
        })
        ..answers['getChatSimilarChats'] = ((_) => {
          'chat_ids': [far - 1],
        })
        ..answers['getChat'] = ((r) => {
          'id': r['chat_id'],
          'title': r['chat_id'] == far ? 'Far Radio' : 'Near Radio',
          'type': {
            '@type': 'chatTypeSupergroup',
            'supergroup_id': 7,
            'is_channel': true,
          },
        })
        ..answers['getSupergroup'] = ((_) => {
          'member_count': 12400,
          'status': {'@type': 'chatMemberStatusLeft'},
        })
        ..history[far] = {
          0: (
            songs: [
              for (var i = 3; i > 0; i--)
                song(i, chat: far, title: 'Wave $i', unique: 'w$i'),
            ],
            next: 0,
            total: null,
          ),
        };
      await tester.tap(tab('Search'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Telegram'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telegram'));
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
    }

    testWidgets('a channel says how many songs it has before you open it', (
      tester,
    ) async {
      await open(tester);
      client.answers['searchPublicChats'] = (_) => {
        'chat_ids': [far - 1, far],
      };
      client.answers['getChatMessageCount'] = (r) => {
        'count': r['chat_id'] == far ? 1292 : 0,
      };
      await type(tester, 'radio');
      expect(find.text('Channel, 1,292 songs, 12.4K subscribers'), findsOne);
      expect(find.text('Near Radio'), findsNothing);
      await tester.tap(find.text('Show all 2'));
      await tester.pumpAndSettle();
      expect(find.text('Channel, no songs, 12.4K subscribers'), findsOne);
      expect(
        tester.getTopLeft(find.text('Near Radio')).dy,
        greaterThan(tester.getTopLeft(find.text('Far Radio')).dy),
      );
      await leave(tester);
    });

    testWidgets('a short name says why there are no channels', (tester) async {
      await open(tester);
      client.answers['searchPublicChats'] = (_) => {'chat_ids': <int>[]};
      await type(tester, 'ebi');
      expect(
        find.text('Type at least 4 letters to find channels.'),
        findsOneWidget,
      );
      await leave(tester);
    });

    testWidgets('a mix has the songs far above the first one, too', (
      tester,
    ) async {
      await open(tester);
      client.history[far] = {
        0: (
          songs: [
            for (var i = 300; i > 0; i--)
              song(i, chat: far, title: 'Wave $i', unique: 'w$i'),
          ],
          next: 0,
          total: null,
        ),
      };
      await type(tester, 'radio');
      await tester.tap(find.text('Far Radio'));
      await tester.pumpAndSettle();
      final list = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position;
      list.jumpTo(list.maxScrollExtent - 1200);
      await tester.pumpAndSettle();
      await audio.setShuffleMode(.all);
      await tester.tap(find.byType(SongRow).at(3));
      await wait(tester);
      expect(queued(), hasLength(300));
      await leave(tester);
    });

    testWidgets('opens a channel, plays it and joins it', (tester) async {
      await open(tester);
      await type(tester, 'radio');
      expect(find.text('Channel, 12.4K subscribers'), findsOneWidget);
      await tester.tap(find.text('Far Radio'));
      await tester.pumpAndSettle();
      expect(find.text('Wave 2'), findsOneWidget);
      await tester.tap(find.text('Wave 2'));
      await wait(tester);
      expect(queued(), ['Wave 3', 'Wave 2', 'Wave 1']);
      expect(client.asked('joinChat'), isEmpty);

      client.answers['joinChat'] = (_) => {'@type': 'chatJoinResultSuccess'};
      await tester.tap(find.text('Join channel'));
      await wait(tester);
      expect(client.asked('joinChat').single['chat_id'], far);
      expect(find.text('Joined'), findsOneWidget);
      expect(await library.unfinished(), [(id: far, from: 0)]);
      await leave(tester);
    });

    testWidgets('never spends a search on the words before', (tester) async {
      await open(tester);
      await type(tester, 'radio');
      await tester.enterText(find.byType(TextField), 'waves');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text('Search all public posts'));
      await tester.tap(find.text('Search all public posts'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(client.asked('searchPublicPosts'), isEmpty);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await leave(tester);
    });

    testWidgets('likes a song of a channel you are not in', (tester) async {
      await open(tester);
      await type(tester, 'radio');
      await tester.tap(find.text('Far Radio'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Wave 2'));
      await wait(tester);
      expect(find.text('Found in 1 chat'), findsOneWidget);
      await tester.tap(find.byTooltip('Like'));
      await wait(tester);
      final liked = await library.page(within: const Within(liked: true));
      expect(liked.single.title, 'Wave 2');
      expect((await library.copies('w2')).single.chat.title, 'Far Radio');
      await leave(tester);
    });

    testWidgets('shows channels like this one', (tester) async {
      await open(tester);
      await type(tester, 'radio');
      await tester.tap(find.text('Far Radio'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Similar channels'));
      await tester.pumpAndSettle();
      expect(find.text('Near Radio'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('searches posts only when told to, and never pays', (
      tester,
    ) async {
      await open(tester);
      client.answers['searchPublicPosts'] = (_) => {
        'messages': [audioPost(5, 'Lost Tape')],
        'next_offset': '',
        'search_limits': {
          'remaining_free_query_count': 2,
          'next_free_query_in': 0,
          'is_current_query_free': true,
        },
        'are_limits_exceeded': false,
      };
      await type(tester, 'tape');
      expect(client.asked('searchPublicPosts'), isEmpty);
      await tester.tap(find.text('Search all public posts'));
      await tester.pumpAndSettle();
      expect(client.asked('searchPublicPosts').single['star_count'], 0);
      expect(find.text('Lost Tape'), findsOneWidget);
      expect(find.text('You have 2 free searches left today.'), findsOneWidget);
      await type(tester, 'tapes');
      expect(find.text('Lost Tape'), findsNothing);
      await leave(tester);
    });

    testWidgets('says when the free searches are used up', (tester) async {
      await open(tester);
      client
        ..answers['searchPublicPosts'] = ((_) => {
          'messages': <Json>[],
          'next_offset': '',
          'are_limits_exceeded': true,
        })
        ..answers['getPublicPostSearchLimits'] = ((_) => {
          'remaining_free_query_count': 0,
          'next_free_query_in': 3600,
          'star_count': 10,
          'is_current_query_free': false,
        });
      await type(tester, 'tape');
      await tester.tap(find.text('Search all public posts'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The next one is at'), findsOneWidget);
      expect(find.text('Search all public posts'), findsNothing);
      await leave(tester);
    });

    group('together with your own', () {
      Future<void> mix(WidgetTester tester) async {
        await open(tester);
        final twin = audioPost(6, 'Song 1');
        twin['content']['audio']['audio']['remote']['unique_id'] = 'u1-1';
        client.answers['searchMessages'] = (_) => {
          'messages': [audioPost(5, 'Lost Tape'), twin],
        };
        await tester.ensureVisible(find.widgetWithText(Pill, 'All'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(Pill, 'All'));
        await tester.pumpAndSettle();
      }

      testWidgets('shows the phone at once and Telegram below it', (
        tester,
      ) async {
        await mix(tester);
        await tester.enterText(find.byType(TextField), 'song');
        await tester.pump(searchPause);
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Song 4'), findsOneWidget);
        expect(find.text('Looking on Telegram…'), findsOneWidget);
        expect(client.asked('searchMessages'), isEmpty);
        expect(find.byKey(const ValueKey('busy')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
        expect(client.asked('searchMessages').single['query'], 'song');
        expect(find.text('Looking on Telegram…'), findsNothing);
        expect(find.byKey(const ValueKey('busy')), findsNothing);
        expect(find.text('More from your chats'), findsOneWidget);
        expect(find.text('Lost Tape'), findsOneWidget);
        expect(find.text('Song 1'), findsOneWidget);
        await leave(tester);
      });

      testWidgets('says that it only knows the phone', (tester) async {
        await mix(tester);
        session.change((s) => s.copyWith(stage: SessionStage.offline));
        await type(tester, 'song 3');
        expect(find.text('Song 3'), findsOneWidget);
        expect(
          find.textContaining('These are from your phone'),
          findsOneWidget,
        );
        await type(tester, 'xyz');
        expect(find.text('No matches'), findsOneWidget);
        await leave(tester);
      });

      testWidgets('asks again when the connection is back', (tester) async {
        await mix(tester);
        final answer = client.answers['searchMessages']!;
        client.answers['searchMessages'] = (_) => const Problem('Lost.');
        await type(tester, 'song');
        expect(find.text('Lost Tape'), findsNothing);
        session.change(
          (s) => s.copyWith(connection: 'connectionStateUpdating'),
        );
        await tester.pump();
        client.answers['searchMessages'] = answer;
        session.change((s) => s.copyWith(connection: 'connectionStateReady'));
        await tester.pumpAndSettle();
        expect(find.text('Lost Tape'), findsOneWidget);
        await leave(tester);
      });

      testWidgets('asks again when it fails after the connection is back', (
        tester,
      ) async {
        await mix(tester);
        final answer = client.answers['searchPublicChats']!;
        final late = Completer<Json>();
        client.late['searchPublicChats'] = late.future;
        await tester.enterText(find.byType(TextField), 'song');
        await tester.pump(const Duration(milliseconds: 800));
        session.change(
          (s) => s.copyWith(connection: 'connectionStateUpdating'),
        );
        await tester.pump();
        session.change((s) => s.copyWith(connection: 'connectionStateReady'));
        await tester.pump();
        client.late.clear();
        client.answers['searchPublicChats'] = answer;
        late.completeError(const Problem('Lost.'));
        await tester.pumpAndSettle();
        expect(client.asked('searchPublicChats'), hasLength(2));
        expect(find.text('Channels and groups'), findsOneWidget);
        await leave(tester);
      });

      testWidgets('hiding the archive takes the old answer away', (
        tester,
      ) async {
        await mix(tester);
        await library.hideArchive(false);
        await type(tester, 'song');
        expect(find.text('Lost Tape'), findsOneWidget);
        client.answers['searchMessages'] = (_) => const Problem('Lost.');
        await library.hideArchive(true);
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        expect(find.text('Song 1'), findsOneWidget);
        expect(find.text('Lost Tape'), findsNothing);
        await leave(tester);
      });

      testWidgets('stops asking for words that were changed', (tester) async {
        await mix(tester);
        final late = Completer<Json>();
        client.late['searchMessages'] = late.future;
        await tester.enterText(find.byType(TextField), 'song');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.enterText(find.byType(TextField), '');
        await tester.pump(const Duration(milliseconds: 800));
        late.complete({'messages': <Json>[], 'next_offset': 'more'});
        await tester.pumpAndSettle();
        expect(client.asked('searchMessages'), hasLength(1));
        await leave(tester);
      });

      testWidgets('goes on when a page has nothing new', (tester) async {
        await mix(tester);
        final twin = audioPost(6, 'Song 1');
        twin['content']['audio']['audio']['remote']['unique_id'] = 'u1-1';
        client.answers['searchMessages'] = (r) => r['offset'] == ''
            ? {
                'messages': [twin],
                'next_offset': 'more',
              }
            : {
                'messages': [audioPost(5, 'Lost Tape')],
                'next_offset': '',
              };
        await type(tester, 'song');
        expect(find.text('Lost Tape'), findsOneWidget);
        await leave(tester);
      });

      testWidgets('a filter leaves Telegram out', (tester) async {
        await mix(tester);
        await tester.tap(find.byTooltip('Filter songs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Under 5 min'));
        await tester.pump();
        await tester.tap(find.text('Show songs'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(Pill, 'All'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Pill>(find.widgetWithText(Pill, 'All')).on,
          isTrue,
        );
        expect(find.byTooltip('Filter songs, 1 on'), findsOneWidget);
        await type(tester, 'song');
        expect(find.text('Song 1'), findsOneWidget);
        expect(find.text('Lost Tape'), findsNothing);
        expect(client.asked('searchMessages'), isEmpty);
        await leave(tester);
      });

      testWidgets('asks nothing for one letter or for an artist', (
        tester,
      ) async {
        await mix(tester);
        await type(tester, 's');
        await tester.tap(find.widgetWithText(Pill, 'Artists'));
        await tester.pumpAndSettle();
        await type(tester, 'raha');
        expect(find.byType(ArtistRow), findsOneWidget);
        expect(client.asked('searchMessages'), isEmpty);
        await leave(tester);
      });
    });

    testWidgets('has the music of your friends', (tester) async {
      await open(tester);
      final audio = audioPost(1, 'Pine')['content']['audio'];
      client
        ..answers['getContacts'] = ((_) => {
          'user_ids': [5],
        })
        ..answers['getUserFullInfo'] = ((_) => {'first_profile_audio': audio})
        ..answers['getUserProfileAudios'] = ((r) => {
          'audios': [if (r['offset'] == 0) audio],
        })
        ..answers['getChat'] = ((_) => {
          'id': 5,
          'title': 'Sara',
          'type': {'@type': 'chatTypePrivate', 'user_id': 5},
        });
      await tester.tap(find.text("Friends' music"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sara'));
      await tester.pumpAndSettle();
      expect(find.text('Music on their profile'), findsOneWidget);
      expect(find.text('Join group'), findsNothing);
      await tester.tap(find.text('Pine'));
      await wait(tester);
      expect(queued(), ['Pine']);
      await leave(tester);
    });

    testWidgets('fits large text', (tester) async {
      await open(tester, text: 2);
      await type(tester, 'radio');
      await tester.tap(find.text('Far Radio'));
      await tester.pumpAndSettle();
      await leave(tester);
    });
  });

  group('from the menu of a song', () {
    const channel = -1000000000005;
    Post post({bool mine = false, int comments = 0}) => (
      parts: const [],
      views: 90,
      comments: comments,
      open: true,
      reactions: [(emoji: '🔥', count: mine ? 8 : 7, mine: mine, plain: true)],
    );
    Json chat(int id, {bool isChannel = false}) => {
      'id': id,
      'title': id == channel ? 'Tapes' : 'Sara',
      'type': id == channel
          ? {'@type': 'chatTypeSupergroup', 'is_channel': true}
          : {'@type': 'chatTypePrivate', 'user_id': id},
    };

    Future<void> open(WidgetTester tester, {double text = 1}) async {
      await show(
        tester,
        songs: [song(1, chat: channel)],
        text: text,
      );
      await library.save(const [], chats: const [Chat(channel, 'Tapes')]);
      client
        ..post = post()
        ..answers['getChat'] = ((r) => chat(r['chat_id'] as int))
        ..answers['getMe'] = ((_) => {'id': 9})
        ..answers['getMessage'] = ((_) => {
          'id': 1,
          'chat_id': channel,
          'content': {
            '@type': 'messageAudio',
            'audio': {
              'audio': {
                'id': 1,
                'size': 1,
                'remote': {'id': 'r', 'unique_id': 'u$channel-1'},
              },
            },
          },
        });
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.tap(tab('Chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tapes').last);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Song 1'));
      await tester.pumpAndSettle();
    }

    testWidgets('a tap on a reaction adds yours, and takes it off', (
      tester,
    ) async {
      await open(tester);
      client.post = post(mine: true);
      await tester.tap(find.text('🔥 7'));
      await tester.pumpAndSettle();
      expect(client.asked('addMessageReaction'), hasLength(1));
      client.post = post();
      await tester.tap(find.text('🔥 8'));
      await tester.pumpAndSettle();
      expect(client.asked('removeMessageReaction'), hasLength(1));
      expect(find.text('🔥 7'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('another reaction can be picked', (tester) async {
      await open(tester);
      client.answers['getMessageAvailableReactions'] = (_) => {
        'top_reactions': [
          {
            'type': {'@type': 'reactionTypeEmoji', 'emoji': '👍'},
            'needs_premium': false,
          },
        ],
        'are_tags': false,
      };
      await tester.tap(find.byTooltip('Add a reaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('👍'));
      await tester.pumpAndSettle();
      expect(
        client.asked('addMessageReaction').single['reaction_type']['emoji'],
        '👍',
      );
      await leave(tester);
    });

    testWidgets('a song is sent only after you say yes', (tester) async {
      await open(tester);
      client
        ..answers['getChats'] = ((_) => {
          'chat_ids': [5],
        })
        ..answers['getMessageProperties'] = ((_) => {'can_be_forwarded': true})
        ..answers['forwardMessages'] = ((_) {
          scheduleMicrotask(
            () => client.posts.add({
              '@type': 'updateMessageSendSucceeded',
              'old_message_id': 3,
              'message': {'id': 9, 'chat_id': 5},
            }),
          );
          return {
            'messages': [
              {'id': 3},
            ],
          };
        });
      Future<void> pick() async {
        await tester.ensureVisible(find.text('Send to a chat'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send to a chat'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sara'));
        await tester.pumpAndSettle();
        expect(find.text('Send to Sara?'), findsOneWidget);
      }

      await pick();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(client.asked('forwardMessages'), isEmpty);
      await tester.longPress(find.text('Song 1'));
      await tester.pumpAndSettle();
      await pick();
      await tester.tap(find.text('Send'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(client.asked('forwardMessages').single['chat_id'], 5);
      expect(find.text('Sent to Sara'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await leave(tester);
    });

    testWidgets('comments can be read and written', (tester) async {
      await open(tester);
      Json said(int id, String text) => {
        'id': id,
        'chat_id': 6,
        'date': 1,
        'sender_id': {'@type': 'messageSenderUser', 'user_id': 5},
        'content': {
          '@type': 'messageText',
          'text': {'text': text},
        },
      };
      client
        ..answers['getMessageThread'] = ((_) => {
          'chat_id': 6,
          'message_thread_id': 2,
          'messages': <Json>[],
        })
        ..answers['getUser'] = ((_) => {'id': 5, 'first_name': 'Sara'})
        ..answers['getMessageThreadHistory'] = ((r) => {
          'messages': [if (r['from_message_id'] == 0) said(4, 'So good')],
        })
        ..answers['sendMessage'] = ((_) {
          scheduleMicrotask(
            () => client.posts.add({
              '@type': 'updateMessageSendSucceeded',
              'old_message_id': 7,
              'message': {'id': 9, 'chat_id': 6},
            }),
          );
          return said(7, 'Agreed');
        });
      expect(find.text('Write a comment'), findsNothing);
      final scope = ProviderScope.containerOf(
        tester.element(find.text('Play').last),
      );
      unawaited(scope.read(settingsProvider.notifier).set('posts', true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Write a comment'));
      await tester.pumpAndSettle();
      expect(find.text('So good'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Agreed');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(client.asked('sendMessage'), hasLength(1));
      expect(find.text('Agreed'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('large text still fits', (tester) async {
      await open(tester, text: 2);
      await leave(tester);
    });
  });

  group('before the first song', () {
    void status(IndexStage stage) =>
        (session.sync.status as ValueNotifier<IndexStatus>).value = (
          stage: stage,
          until: null,
        );
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('home and chats show that the search goes on', (tester) async {
      await show(tester, songs: const []);
      status(IndexStage.running);
      await settle(tester);
      expect(find.text('Looking for music'), findsOneWidget);
      expect(find.byType(EmptyLines), findsOneWidget);
      expect(find.text('No music here yet'), findsNothing);
      await tester.tap(tab('Chats'));
      await settle(tester);
      expect(find.text('Looking for music'), findsOneWidget);
      expect(find.text('No music found'), findsNothing);
      await leave(tester);
    });

    testWidgets('without a connection they say what it waits for', (
      tester,
    ) async {
      await show(tester, songs: const []);
      status(IndexStage.idle);
      await settle(tester);
      expect(find.text('Waiting for a connection'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a search that stopped can go on', (tester) async {
      await show(tester, songs: const []);
      status(IndexStage.failed);
      await settle(tester);
      expect(find.text('The search stopped'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a damaged list is not still loading', (tester) async {
      await show(
        tester,
        songs: const [],
        home: ProviderScope(
          overrides: [
            chatsProvider.overrideWithValue(
              const AsyncError('damaged', StackTrace.empty),
            ),
          ],
          child: const CustomScrollView(
            slivers: [FirstSearch(none: Empty(Icons.abc, 'None', ''))],
          ),
        ),
      );
      status(IndexStage.damaged);
      await settle(tester);
      expect(find.byType(EmptyLines), findsNothing);
      expect(find.textContaining('is damaged'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('only a search that is done says there is nothing', (
      tester,
    ) async {
      await show(tester, songs: const []);
      status(IndexStage.done);
      await settle(tester);
      expect(find.text('No music here yet'), findsOneWidget);
      expect(find.byType(EmptyLines), findsNothing);
      await leave(tester);
    });

    testWidgets('large text fits on a small phone', (tester) async {
      await show(tester, songs: const [], text: 2, size: const Size(320, 568));
      for (final stage in IndexStage.values) {
        status(stage);
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
      await leave(tester);
    });
  });
}
