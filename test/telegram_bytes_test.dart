import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';

import 'fake_tdlib.dart';

const mib = 1024 * 1024;

void main() {
  late FakeTdlib td;
  late TelegramBytes bytes;

  Future<void> start(int size, {int stallMs = 2000, int lostMs = 3000}) async {
    td = await FakeTdlib.create(size);
    bytes = TelegramBytes(
      td.call,
      td.song,
      td.updates,
      stall: Duration(milliseconds: stallMs),
      patience: const Duration(milliseconds: 50),
      lost: Duration(milliseconds: lostMs),
    );
    addTearDown(() async {
      await bytes.cancel();
      await td.dispose();
    });
  }

  /// Reads like the range server.
  Future<Uint8List> all(int from, int to, {int block = 256 * 1024}) async {
    final out = BytesBuilder();
    for (var at = from; at < to;) {
      final next = at + block < to ? at + block : to;
      final data = await bytes.read(at, next, () => true);
      expect(data, isNotEmpty);
      expect(data.length, lessThanOrEqualTo(next - at));
      out.add(data);
      at += data.length;
    }
    return out.takeBytes();
  }

  test('reading in order needs one download', () async {
    await start(3 * mib);
    expect(await all(0, 2 * mib), td.data.sublist(0, 2 * mib));
    final asked = td.sent('downloadFile').single;
    expect((asked['offset'], asked['limit']), (0, 0));
    expect((asked['priority'], asked['synchronous']), (32, false));
  });

  test('a song that only has its start does not block a download', () async {
    await start(3 * mib);
    await bytes.prefetch(bytes: 64 * 1024);
    for (var i = 0; i < 200 && td.active; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await bytes.completePath();
    expect(TelegramBytes.uses(td.song.fileId), isFalse);
    await bytes.read(0, 1024, () => true);
    expect(TelegramBytes.uses(td.song.fileId), isTrue);
  });

  test('the first bytes arrive long before the whole file', () async {
    await start(8 * mib);
    final first = await bytes.read(0, 64 * 1024, () => true);
    expect(first.length, greaterThanOrEqualTo(16 * 1024));
    expect(td.complete, isFalse);
  });

  test('a small range is returned whole', () async {
    await start(mib);
    expect(await bytes.read(0, 2, () => true), td.data.sublist(0, 2));
    final tail = td.data.length - 5;
    expect(
      await bytes.read(tail, td.data.length, () => true),
      td.data.sublist(tail),
    );
  });

  test('a jump moves the download, and going back still works', () async {
    await start(6 * mib);
    await bytes.read(0, 64 * 1024, () => true);
    const jump = 5 * mib + 123;
    expect(
      await all(jump, jump + mib ~/ 2),
      td.data.sublist(jump, jump + mib ~/ 2),
    );
    expect(td.sent('downloadFile').map((r) => r['offset']), [0, jump]);
    expect(await all(mib, 2 * mib), td.data.sublist(mib, 2 * mib));
  });

  test('two readers far apart both finish', () async {
    await start(4 * mib);
    const tail = 4 * mib - mib ~/ 4;
    final both = await Future.wait([
      all(0, 2 * mib),
      all(tail, 4 * mib),
    ]).timeout(const Duration(seconds: 5));
    expect(both[0], td.data.sublist(0, 2 * mib));
    expect(both[1], td.data.sublist(tail));
  });

  test('a short outage is only a wait', () async {
    await start(2 * mib);
    await bytes.read(0, 64 * 1024, () => true);
    td.online = false;
    Timer(const Duration(milliseconds: 400), () => td.online = true);
    expect(await all(0, 2 * mib), td.data);
  });

  test('a part that hangs is asked for again', () async {
    await start(4 * mib, lostMs: 100);
    td.stuck.addAll([0, 40]);
    final watch = Stopwatch()..start();
    expect(await all(0, 4 * mib), td.data);
    expect(watch.elapsedMilliseconds, lessThan(1500));
    final asked = td.sent('downloadFile').map((r) => r['offset']);
    expect(asked.first, 0);
    expect(asked.length, inInclusiveRange(2, 3));
  });

  test('a part of the next song that hangs is too, within its limit', () async {
    await start(4 * mib, lostMs: 100);
    td.stuck.add(3);
    await bytes.prefetch();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(await bytes.here(0), mib);
    final last = td.sent('downloadFile').last;
    expect((last['offset'], last['limit']), (3 * 16384, mib - 3 * 16384));
    // That was all of it, so nothing more is asked.
    expect(td.sent('downloadFile').length, 2);
  });

  test('nothing is asked for twice while nothing arrives', () async {
    await start(4 * mib, lostMs: 50);
    await bytes.read(0, 1000, () => true);
    td.online = false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final asked = td.requests.length;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(td.sent('cancelDownloadFile'), isEmpty);
    expect(td.requests.length, asked);
  });

  test('a download that goes on later gets its time', () async {
    await start(4 * mib, lostMs: 300);
    await bytes.prefetch();
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(td.active, isFalse);
    td.stuck.add(64);
    final read = bytes.read(mib, mib + 1000, () => true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(td.sent('cancelDownloadFile'), isEmpty);
    expect(await read, td.data.sublist(mib, mib + 1000));
    expect(td.sent('cancelDownloadFile').length, 1);
  });

  test('a part that hangs is left to a newer reader of the song', () async {
    td = await FakeTdlib.create(4 * mib);
    addTearDown(td.dispose);
    final gate = Completer<void>();
    var held = false;
    bytes = TelegramBytes(
      (request) async {
        if (request['@type'] == 'cancelDownloadFile' && !gate.isCompleted) {
          held = true;
          await gate.future;
          return {'@type': 'ok'};
        }
        return td.call(request);
      },
      td.song,
      td.updates,
      lost: const Duration(milliseconds: 50),
    );
    addTearDown(bytes.cancel);
    td.stuck.add(3);
    await bytes.prefetch();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(held, isTrue);
    final newer = TelegramBytes(
      td.call,
      td.song,
      td.updates,
      lost: const Duration(hours: 1),
    );
    addTearDown(newer.cancel);
    await newer.prefetch(bytes: 3 * mib);
    final asked = td.sent('downloadFile').length;
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(td.sent('downloadFile').length, asked);
    expect(td.limit, 3 * mib);
  });

  test('the start of a song can grow after a part of it hung', () async {
    await start(4 * mib, lostMs: 100);
    td.stuck.add(3);
    await bytes.prefetch();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await bytes.prefetch(bytes: bytes.length);
    final last = td.sent('downloadFile').last;
    expect((last['offset'], last['limit']), (3 * 16384, 4 * mib - 3 * 16384));
  });

  test('a slow download is left alone', () async {
    await start(mib, lostMs: 100);
    td
      ..every = const Duration(milliseconds: 60)
      ..burst = 1;
    await bytes.read(0, 1000, () => true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(td.sent('cancelDownloadFile'), isEmpty);
  });

  test('a long outage says the connection stalled', () async {
    await start(2 * mib, stallMs: 200);
    td.online = false;
    await expectLater(bytes.read(0, 1000, () => true), throwsA(isA<Stalled>()));
  });

  test('a download that dies is started again', () async {
    await start(mib);
    td.failures = 2;
    expect(await all(0, mib), td.data);
    expect(td.sent('downloadFile').length, 3);
  });

  test('a download that keeps dying is reported as a bad file', () async {
    await start(mib);
    td.failures = 1000;
    await expectLater(
      bytes.read(0, 1000, () => true),
      throwsA(isA<Problem>().having((e) => e is Stalled, 'stalled', isFalse)),
    );
  });

  test('a song is not blamed for downloads that end while offline', () async {
    final td = await FakeTdlib.create(mib);
    addTearDown(td.dispose);
    var online = false;
    final song = TelegramBytes(
      td.call,
      td.song,
      td.updates,
      stall: const Duration(seconds: 2),
      patience: const Duration(milliseconds: 20),
      online: () => online,
    );
    addTearDown(song.cancel);
    td.failures = 1;
    final read = song.read(0, 1000, () => true);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    // It is not asked for again and again either.
    expect(td.sent('downloadFile').length, 1);
    online = true;
    expect(await read, td.data.sublist(0, 1000));

    online = false;
    final other = TelegramBytes(
      td.call,
      td.song,
      const Stream.empty(),
      stall: const Duration(milliseconds: 600),
      patience: const Duration(milliseconds: 20),
      online: () => online,
    );
    addTearDown(other.cancel);
    td.failures = 1000;
    await expectLater(
      other.read(mib - 1000, mib, () => true),
      throwsA(isA<Stalled>()),
    );
  });

  test('a refused download is not called a connection problem', () async {
    final song = (await FakeTdlib.create(1000));
    addTearDown(song.dispose);
    final gone = TelegramBytes(
      (r) async => r['@type'] == 'downloadFile'
          ? throw const Problem('gone')
          : await song.call(r),
      song.song,
      song.updates,
    );
    await expectLater(
      gone.read(0, 10, () => true),
      throwsA(isA<Problem>().having((e) => e is Stalled, 'stalled', isFalse)),
    );
    await gone.cancel();
  });

  test('cancel ends waiting reads and stops the download', () async {
    await start(mib);
    td.online = false;
    final waiting = bytes.read(0, 1000, () => true);
    final failed = expectLater(waiting, throwsA(isA<Problem>()));
    await pumpEventQueue();
    await bytes.cancel();
    await failed;
    expect(td.sent('cancelDownloadFile').length, 1);
  });

  test('a reader that left stops waiting', () async {
    await start(mib);
    td.online = false;
    var here = true;
    final waiting = bytes.read(0, 1000, () => here);
    final failed = expectLater(waiting, throwsA(isA<Problem>()));
    await pumpEventQueue();
    here = false;
    await failed.timeout(const Duration(seconds: 1));
  });

  test('prefetch is small and polite until the song starts', () async {
    await start(4 * mib);
    bytes.priority = 16;
    await bytes.prefetch();
    final asked = td.sent('downloadFile').single;
    expect((asked['priority'], asked['limit']), (16, mib));
    bytes.priority = 32;
    expect(await all(0, 2 * mib), td.data.sublist(0, 2 * mib));
    final last = td.sent('downloadFile').last;
    expect((last['priority'], last['limit']), (32, 0));
  });

  test('prefetch can ask for more, but not take a reader back', () async {
    await start(4 * mib);
    await bytes.prefetch();
    await bytes.prefetch();
    await bytes.prefetch(bytes: 8 * mib);
    expect(td.sent('downloadFile').map((r) => r['limit']), [mib, 4 * mib]);
    await bytes.read(0, 1000, () => true);
    final asked = td.sent('downloadFile').length;
    await bytes.prefetch(bytes: 8 * mib);
    expect(td.sent('downloadFile').length, asked);
  });

  test('raising the priority of a running download asks again', () async {
    await start(4 * mib);
    bytes.priority = 16;
    await bytes.read(0, 1000, () => true);
    bytes.priority = 32;
    await pumpEventQueue();
    expect(td.sent('downloadFile').map((r) => r['priority']), [16, 32]);
  });

  test('loaded reaches one at the end of the song', () async {
    await start(mib);
    expect(bytes.loaded.value, 0);
    await all(0, mib);
    expect(bytes.loaded.value, 1);
  });

  test('a file renamed by tdlib is found again', () async {
    await start(mib);
    await all(0, mib);
    final moved = await File(td.path).rename('${td.folder.path}/song.mp3');
    td.path = moved.path;
    expect(await bytes.read(10, 20, () => true), td.data.sublist(10, 20));
    expect(await bytes.completePath(), moved.path);
  });

  test('closing one copy of a song leaves the other downloading', () async {
    await start(mib);
    await bytes.read(0, 1000, () => true);
    final copy = TelegramBytes(td.call, td.song, td.updates);
    addTearDown(copy.cancel);
    await copy.read(0, 1000, () => true);
    await bytes.cancel();
    expect(td.sent('cancelDownloadFile'), isEmpty);
    await copy.cancel();
    expect(td.sent('cancelDownloadFile').length, 1);
  });

  test(
    'a reader left behind by a seek does not take the window back',
    () async {
      await start(6 * mib);
      td.online = false;
      final old = bytes.read(0, 1000, () => true, newest: () => false);
      unawaited(old.then((_) {}, onError: (Object _) {}));
      await pumpEventQueue();
      final seek = bytes.read(5 * mib, 5 * mib + 1000, () => true);
      unawaited(seek.then((_) {}, onError: (Object _) {}));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(td.sent('downloadFile').map((r) => r['offset']), [0, 5 * mib]);
      td.online = true;
      expect(await seek, td.data.sublist(5 * mib, 5 * mib + 1000));
    },
  );

  test('a new reader does not restart the stall clock', () async {
    await start(mib, stallMs: 600);
    td.online = false;
    final watch = Stopwatch()..start();
    final first = expectLater(
      bytes.read(0, 1000, () => true),
      throwsA(isA<Stalled>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await expectLater(bytes.read(0, 1000, () => true), throwsA(isA<Stalled>()));
    await first;
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(bytes.stalled, isTrue);
  });

  test('new bytes end a stall', () async {
    await start(2 * mib, stallMs: 300);
    td.online = false;
    await expectLater(bytes.read(0, 1000, () => true), throwsA(isA<Stalled>()));
    td.online = true;
    await bytes.read(0, 1000, () => true);
    expect(bytes.stalled, isFalse);
  });

  test('a request that times out is a stall', () async {
    await start(mib);
    final slow = TelegramBytes(
      (_) async => throw TimeoutException('slow'),
      td.song,
      td.updates,
    );
    await expectLater(slow.read(0, 10, () => true), throwsA(isA<Stalled>()));
    expect(slow.stalled, isTrue);
    await slow.cancel();
  });
}
