import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/downloads.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart' hide Downloads, SongRow;
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/library/song_row.dart';
import 'package:gramix/ui/features/library/song_page.dart';
import 'package:gramix/ui/features/library/artists_page.dart';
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

  bool out = false;
  @override
  Future<bool> signOut() async => out = true;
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
}
