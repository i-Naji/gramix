import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

void main() {
  late Library library;
  late FakeClient client;
  late List<Duration> slept;
  late bool busy;
  late int now;

  const looked = (next: '', since: 0, started: 0, synced: 10000);

  setUp(() async {
    library = Library(LibraryDb(NativeDatabase.memory()), perChat: 4);
    await library.save([], point: looked);
    addTearDown(library.close);
    client = FakeClient();
    slept = [];
    busy = false;
    now = 10000;
  });

  Indexer indexer({FutureOr<void> Function(Duration)? sleep}) => Indexer(
    client,
    library,
    busy: () => busy,
    clock: () => DateTime.fromMillisecondsSinceEpoch(now * 1000),
    sleep: (time) async {
      slept.add(time);
      await sleep?.call(time);
    },
  );

  void threePages() => client.pages.addAll({
    '': [
      (songs: [song(9), song(8, chat: 2)], next: 'b'),
    ],
    'b': [(songs: <Song>[], next: 'c')],
    'c': [
      (songs: [song(7)], next: ''),
    ],
  });

  Future<int> stored() => library.count().first;

  test('walks through all pages, empty ones too', () async {
    threePages();
    final job = indexer();
    await job.run();
    expect(client.askedPages.map((a) => a.offset), ['', 'b', 'c']);
    expect(await stored(), 3);
    expect(job.status.value.stage, IndexStage.done);
    expect(await library.point(), (
      next: '',
      since: 0,
      started: 0,
      synced: now,
    ));
  });

  test('says that it looks for songs while a chat has none', () async {
    threePages();
    final seen = <IndexStage>[];
    final job = indexer();
    job.status.addListener(() => seen.add(job.status.value.stage));
    await job.run();
    expect(seen, contains(IndexStage.running));
    seen.clear();
    client.pages[''] = [
      FloodWait(const Duration(seconds: 3)),
      (songs: <Song>[], next: ''),
    ];
    await job.run();
    expect(seen.toSet(), {IndexStage.checking, IndexStage.done});
  });

  test('asks for each chat title once', () async {
    threePages();
    await indexer().run();
    await indexer().run();
    expect(client.log.where((l) => l.startsWith('title')), [
      'title 1',
      'title 2',
    ]);
  });

  test('goes on where it was stopped', () async {
    threePages();
    late Indexer first;
    first = indexer(
      sleep: (_) {
        if (client.askedPages.length == 2) unawaited(first.stop());
      },
    );
    await first.run();
    expect(client.askedPages, hasLength(2));
    expect((await library.point()).next, 'c');
    now += 500;
    await indexer().run();
    expect(client.askedPages[2], (offset: 'c', minDate: 6400));
    expect(client.askedPages[3], (offset: '', minDate: 10000 - 3600));
    expect(await stored(), 3);
    expect((await library.point()).synced, 10500);
  });

  test('a stop during a request saves nothing and returns', () async {
    threePages();
    client.paging = Completer();
    final job = indexer();
    final run = job.run();
    await pumpEventQueue();
    final stop = job.stop();
    client.paging!.complete();
    await stop;
    await run;
    expect(await stored(), 0);
    expect(job.status.value.stage, IndexStage.idle);
  });

  test('waits as long as Telegram says, then asks again', () async {
    await library.save([], chats: const [Chat(1, 'New', kind: ChatKind.group)]);
    client.pages[''] = [
      FloodWait(const Duration(seconds: 30)),
      (songs: [song(1)], next: ''),
    ];
    final job = indexer();
    final seen = <IndexStage>[];
    job.status.addListener(() => seen.add(job.status.value.stage));
    await job.run();
    expect(slept, contains(const Duration(seconds: 30)));
    expect(client.askedPages.map((a) => a.offset), ['', '']);
    expect(seen, containsAllInOrder([IndexStage.waiting, IndexStage.done]));
  });

  test('a lost connection is tried again, with longer breaks', () async {
    client.pages[''] = [
      TimeoutException('slow'),
      const Problem('no'),
      (songs: [song(1)], next: ''),
    ];
    final job = indexer();
    await job.run();
    expect(job.status.value.stage, IndexStage.done);
    final breaks = slept.where((t) => t.inSeconds > 0).toList();
    expect(breaks, hasLength(2));
    expect(breaks.last, greaterThan(breaks.first));
  });

  test('stops instead of going round in circles', () async {
    client.pages.addAll({
      '': [
        (songs: [song(1)], next: 'b'),
      ],
      'b': [(songs: <Song>[], next: 'b')],
    });
    final job = indexer();
    await job.run();
    expect(job.status.value.stage, IndexStage.failed);
    expect(client.askedPages, hasLength(2));
  });

  test('music goes first', () async {
    threePages();
    busy = true;
    final job = indexer(
      sleep: (_) {
        expect(client.askedPages, isEmpty);
        if (slept.length == 3) busy = false;
      },
    );
    client.pages.remove('b');
    client.pages[''] = [
      (songs: [song(1)], next: ''),
    ];
    await job.run();
    expect(slept.length, greaterThanOrEqualTo(3));
    expect(await stored(), 1);
  });

  test('the next run only looks at newer posts', () async {
    await indexer().run();
    now = 50000;
    client.askedPages.clear();
    await indexer().run();
    expect(client.askedPages, [(offset: '', minDate: 10000 - 3600)]);
    expect((await library.point()).synced, 50000);
  });

  test('a run that was cut off keeps its start date', () async {
    await indexer().run();
    now = 50000;
    client.pages.addAll({
      '': [
        (songs: [song(1)], next: 'b'),
      ],
      'b': [
        (songs: [song(2)], next: ''),
      ],
    });
    late Indexer cut;
    client.askedPages.clear();
    cut = indexer(sleep: (_) => unawaited(cut.stop()));
    await cut.run();
    now = 90000;
    await indexer().run();
    expect(client.askedPages[1], (offset: 'b', minDate: 6400));
    expect(client.askedPages[2], (offset: '', minDate: 50000 - 3600));
    expect((await library.point()).synced, 90000);
  });

  test('a place Telegram no longer accepts starts the run again', () async {
    await library.save(
      [],
      point: (next: 'old', since: 9, started: 500, synced: 400),
    );
    client.pages.addAll({
      'old': [const Problem('bad offset')],
      '': [
        (songs: [song(1)], next: ''),
      ],
    });
    final job = indexer();
    await job.run();
    expect(client.askedPages.map((a) => a.offset).toSet(), {'old', ''});
    expect(job.status.value.stage, IndexStage.done);
    expect(await stored(), 1);
  });

  test('stop does not wait for an answer', () async {
    client.paging = Completer();
    final job = indexer();
    unawaited(job.run());
    await pumpEventQueue();
    await job.stop().timeout(const Duration(seconds: 1));
    expect(job.status.value.stage, IndexStage.idle);
  });

  test('an outage does not lose the place', () async {
    await library.save(
      [],
      point: (next: 'p', since: 9, started: 500, synced: 400),
    );
    client.pages['p'] = [
      for (var i = 0; i < 6; i++) TimeoutException('offline'),
      (songs: [song(1)], next: ''),
    ];
    await indexer().run();
    expect(client.askedPages.take(7).map((a) => a.offset).toSet(), {'p'});
  });

  test('a chat without a title does not hold up the rest', () async {
    threePages();
    client.nameless.add(2);
    final job = indexer();
    await job.run();
    expect(job.status.value.stage, IndexStage.done);
    expect(await stored(), 3);
    expect(await library.chatIds(), {1});
  });

  test('gives up when Telegram keeps refusing', () async {
    client.pages[''] = [const Problem('no')];
    final job = indexer();
    await job.run().timeout(const Duration(seconds: 5));
    expect(job.status.value.stage, IndexStage.failed);
    expect(client.askedPages.length, lessThan(10));
  });

  test('a call during a run looks again afterwards', () async {
    client.paging = Completer();
    final job = indexer();
    final run = job.run();
    await pumpEventQueue();
    unawaited(job.run());
    client.paging!.complete();
    await run;
    expect(client.askedPages, hasLength(2));
  });

  group('a chat joined later', () {
    setUp(() async {
      await indexer().run();
      now = 50000;
      client.log.clear();
      client.pages[''] = [
        (songs: [song(90, chat: 5)], next: ''),
      ];
      client.history[5] = {
        0: (songs: [song(90, chat: 5), song(50, chat: 5)], next: 50, total: 3),
        50: (songs: [song(10, chat: 5)], next: 0, total: 3),
      };
    });

    test('gets its old songs too, once', () async {
      await indexer().run();
      expect(await library.count(within: const Within(chat: 5)).first, 3);
      await indexer().run();
      expect(client.log, ['title 5', 'history 5 0', 'history 5 50']);
    });

    test('goes on where it was cut off', () async {
      late Indexer cut;
      cut = indexer(
        sleep: (_) {
          if (client.log.last == 'history 5 0') unawaited(cut.stop());
        },
      );
      await cut.run();
      expect(await library.count(within: const Within(chat: 5)).first, 2);
      await indexer().run();
      expect(client.log.last, 'history 5 50');
      expect(await library.count(within: const Within(chat: 5)).first, 3);
    });

    test('is asked once in each run when Telegram refuses', () async {
      client.history[5] = {0: const Problem('private')};
      final job = indexer();
      await job.run();
      expect(job.status.value.stage, IndexStage.done);
      expect(client.log.where((l) => l == 'history 5 0'), hasLength(1));
      expect(await library.unfinished(), [(id: 5, from: 0)]);
    });
  });

  group('the first run', () {
    /// Has songs numbered down from [songs], in pages of two.
    void chat(int id, int songs) => client.history[id] = {
      for (var i = songs; i > 0; i -= 2)
        i == songs ? 0 : i + 1: (
          songs: [
            song(i, chat: id),
            if (i > 1) song(i - 1, chat: id),
          ],
          next: i > 2 ? i - 1 : 0,
          total: songs,
        ),
    };
    List<String> asked() => [
      for (final line in client.log)
        if (line.startsWith('history')) line.substring(8),
    ];
    Future<int> kept(int id) => library.count(within: Within(chat: id)).first;

    setUp(() async {
      await library.clear();
      chat(1, 9);
      chat(2, 3);
      chat(3, 1);
      client
        ..chatList = [2, 1]
        ..archived = [3, 4];
    });

    test('gives each chat a page before any gets a second', () async {
      final job = indexer();
      await job.run();
      expect(asked(), ['2 0', '1 0', '3 0', '4 0', '2 2', '1 8']);
      expect((await kept(1), await kept(2), await kept(3)), (4, 3, 1));
      expect(client.askedPages, [(offset: '', minDate: 0)]);
      expect((await library.point()).synced, 10000);
      expect(job.status.value.stage, IndexStage.done);
      final chats = {
        for (final c in await library.chats().first) c.chat.id: c.songs,
      };
      expect(chats, {1: 9, 2: 3, 3: 1});
      expect(await library.depth(1).first, (
        from: 6,
        kept: 4,
        total: 9,
        keepAll: false,
      ));
      expect((await library.depth(2).first)?.from, isNull);
    });

    test('counts what all chats have, also on Telegram', () async {
      await library.save([], chats: const [Chat(1, 'A'), Chat(2, 'B')]);
      expect(await library.everywhere().first, (songs: 0, open: 2, chats: 2));
      await indexer().run();
      expect(await library.everywhere().first, (songs: 13, open: 0, chats: 4));
    });

    test('goes on with the chats that are left', () async {
      late Indexer cut;
      cut = indexer(
        sleep: (_) {
          if (asked().length == 2) unawaited(cut.stop());
        },
      );
      await cut.run();
      client.log.clear();
      client.askedPages.clear();
      now = 20000;
      final seen = <IndexStage>{};
      final job = indexer();
      job.status.addListener(() => seen.add(job.status.value.stage));
      await job.run();
      expect(asked(), ['3 0', '4 0', '2 2', '1 8']);
      expect(client.askedPages, [(offset: '', minDate: 6400)]);
      expect(seen, contains(IndexStage.running));
    });

    test('shows the newest songs before it has the list of chats', () async {
      client
        ..chatList = null
        ..pages[''] = [
          (songs: [song(9), song(1, chat: 3)], next: 'more'),
        ];
      await indexer().run();
      expect(await library.count().first, 2);
      expect(await library.point(), Library.start);
      client.chatList = [2, 1];
      await indexer().run();
      expect((await kept(1), await kept(2), await kept(3)), (4, 3, 1));
    });

    test('a slow list of chats holds up nothing later on', () async {
      await indexer().run();
      final list = client.listing = Completer();
      chat(5, 1);
      client.chatList = [2, 1, 5];
      await library.save([], chats: const [Chat(4, 'Four')]);
      await library.keepAll(1, true);
      final run = indexer().run();
      await pumpEventQueue();
      expect(await kept(1), 9);
      list.complete();
      await run;
      expect(await kept(5), 1);
    });

    test('needs the list of chats', () async {
      client.chatList = null;
      final job = indexer();
      await job.run();
      expect(job.status.value.stage, IndexStage.failed);
      expect((await library.point()).synced, 0);
    });

    test('stops early when the phone has enough', () async {
      library = Library(library.db, perChat: 4, room: 5);
      await indexer().run();
      expect(asked(), ['2 0', '1 0', '3 0', '4 0']);
      expect(await library.count().first, 5);
    });

    test('gets every song of a chat you want to have', () async {
      await indexer().run();
      await library.keepAll(1, true);
      await indexer().run();
      expect(await kept(1), 9);
      expect((await library.depth(1).first)?.from, isNull);
      await library.keepAll(1, false);
      client.log.clear();
      await indexer().run();
      expect(await kept(1), 4);
      expect(asked(), isEmpty);
      expect((await library.depth(1).first)?.total, 9);
    });

    test('a wish during the clean-up is not lost', () async {
      final trimming = _Trimming(library.db);
      library = trimming;
      late Indexer job;
      trimming.onTrim = () async {
        await library.keepAll(1, true);
        unawaited(job.run());
      };
      job = indexer();
      await job.run();
      expect(await kept(1), 9);
    });

    test('the chat you open gets its songs first', () async {
      late Indexer job;
      job = indexer(
        sleep: (_) {
          if (asked().length == 1) job.prefer(1);
        },
      );
      await job.run();
      expect(asked(), ['2 0', '1 0', '1 8', '3 0', '4 0', '2 2']);
    });

    test('a chat you left waits for its turn again', () async {
      late Indexer job;
      job = indexer(
        sleep: (_) {
          if (asked().length == 1) job.prefer(1);
          if (asked().length == 2) job.release(1);
        },
      );
      await job.run();
      expect(asked(), ['2 0', '1 0', '3 0', '4 0', '2 2', '1 8']);
    });

    test('new songs go first', () async {
      late Indexer job;
      job = indexer(
        sleep: (_) {
          if (asked().length == 1 && client.askedPages.length == 1) {
            unawaited(job.run());
          }
        },
      );
      await job.run();
      expect(client.askedPages, hasLength(2));
      expect(asked(), ['2 0', '1 0', '3 0', '4 0', '2 2', '1 8']);
    });
  });

  test('chat photos come before a long search through all posts', () async {
    await library.save([song(1)], chats: const [Chat(1, 'Old')], whole: true);
    threePages();
    late Indexer job;
    job = indexer(sleep: (_) => unawaited(job.stop()));
    await job.run();
    expect(client.askedPages, hasLength(1));
    expect(await library.withoutDetails(), isEmpty);
  });

  test('asks for the kind and photo of a chat that has none', () async {
    await library.save([song(1)], chats: const [Chat(1, 'Old')], whole: true);
    await indexer().run();
    final chat = (await library.chats().first).single.chat;
    expect((chat.title, chat.kind), ('Chat 1', ChatKind.channel));
    client.log.clear();
    await indexer().run();
    expect(client.log, isEmpty);
  });
}

class _Trimming extends Library {
  _Trimming(super.db) : super(perChat: 4);
  Future<void> Function()? onTrim;
  @override
  Future<void> trim({int step = 2000}) async {
    await super.trim(step: step);
    final call = onTrim;
    onTrim = null;
    await call?.call();
  }
}
