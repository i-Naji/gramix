import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/data/telegram/telegram.dart';

class Fixture implements SongBytes {
  final bytes = Uint8List.fromList(
    List.generate(700123, (i) => (i * 31 + 7) % 251),
  );
  final reads = <Span>[];
  final leads = <bool Function()>[];
  bool closed = false, fail = false, short = false, empty = false;
  Completer<void>? blocked;
  final started = Completer<void>();
  bool? obsolete;
  @override
  int get length => bytes.length;
  @override
  String get mime => 'audio/mpeg';
  @override
  Future<void> cancel() async {
    closed = true;
  }

  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    reads.add((start: start, end: end));
    leads.add(newest!);
    if (fail) throw const Problem('Fixture failure');
    if (blocked != null && start == 0) {
      if (!started.isCompleted) started.complete();
      await blocked!.future;
      obsolete = !current();
    }
    if (empty) return Uint8List(0);
    return bytes.sublist(start, short && end - start > 1 ? end - 1 : end);
  }
}

void main() {
  late RangeServer server;
  late Uri song;
  late HttpClient client;
  late Fixture data;
  setUp(() async {
    data = Fixture();
    server = await RangeServer.open();
    song = server.add(data);
    client = HttpClient()..findProxy = (_) => 'DIRECT';
  });
  tearDown(() async {
    client.close(force: true);
    await server.close();
    expect(data.closed, isTrue);
  });

  Future<HttpClientResponse> get({
    String? range,
    String method = 'GET',
    Uri? uri,
  }) async {
    final r = await client.openUrl(method, uri ?? song);
    if (range != null) r.headers.set('range', range);
    return r.close().timeout(const Duration(seconds: 4));
  }

  Future<Uint8List> body(HttpClientResponse r) async {
    final b = BytesBuilder();
    await for (final v in r) {
      b.add(v);
    }
    return b.toBytes();
  }

  test('asking for the size downloads nothing', () async {
    final r = await get(method: 'HEAD');
    expect(r.statusCode, 200);
    expect(r.contentLength, data.length);
    expect(r.headers.value('accept-ranges'), 'bytes');
    expect(await body(r), isEmpty);
    expect(data.reads, isEmpty);
  });
  test('a whole song arrives as it is', () async {
    final r = await get();
    expect(r.statusCode, 200);
    expect(r.headers.contentType!.mimeType, 'audio/mpeg');
    expect(await body(r), data.bytes);
    expect(data.reads.length, 4);
    expect(data.reads.first, (start: 0, end: RangeServer.firstChunk));
    expect(data.reads.every((s) => s.end - s.start <= RangeServer.chunk), true);
  });
  test(
    'forward and backward seek, suffix, open end, clamp and final byte',
    () async {
      for (final (range, start, end) in [
        ('bytes=350002-660003', 350002, 660004),
        ('bytes=12-20', 12, 21),
        ('bytes=-49', data.length - 49, data.length),
        ('bytes=699000-', 699000, data.length),
        ('bytes=700100-999999', 700100, data.length),
        ('bytes=700122-700122', 700122, data.length),
      ]) {
        final r = await get(range: range);
        expect(r.statusCode, 206);
        expect(r.contentLength, end - start);
        expect(
          r.headers.value('content-range'),
          'bytes $start-${end - 1}/${data.length}',
        );
        expect(await body(r), data.bytes.sublist(start, end));
      }
    },
  );
  test('seek starts with a small block at the requested offset', () async {
    final r = await get(range: 'bytes=100000-500000');
    expect(await body(r), data.bytes.sublist(100000, 500001));
    expect(data.reads.first, (
      start: 100000,
      end: 100000 + RangeServer.firstChunk,
    ));
  });
  test('ranges that make no sense return 416', () async {
    for (final s in [
      'bytes=700123-',
      'items=4-',
      'bytes=6-2',
      'bytes=-0',
      'bytes=0-1,4-6',
      'bytes=-',
      'bytes=abc',
      'bytes=9223372036854775808-',
    ]) {
      final r = await get(range: s);
      expect(r.statusCode, 416, reason: s);
      expect(r.headers.value('content-range'), 'bytes */${data.length}');
      await r.drain<void>();
    }
    expect(data.reads, isEmpty);
  });
  test('a wrong token or method gets no audio', () async {
    final wrong = await get(uri: song.replace(path: '/not-a-song'));
    expect(wrong.statusCode, 404);
    await wrong.drain<void>();
    final post = await get(method: 'POST');
    expect(post.statusCode, 405);
    await post.drain<void>();
    expect(data.reads, isEmpty);
  });
  test('a slow read and an overlapping probe can both finish', () async {
    data.blocked = Completer<void>();
    final old = get(range: 'bytes=0-4')
        .then(body)
        .then<Object>((bytes) => bytes.length, onError: (Object _) => 'closed');
    await data.started.future;
    final newer = await get(range: 'bytes=600000-600013');
    expect(await body(newer), data.bytes.sublist(600000, 600014));
    data.blocked!.complete();
    expect(await old.timeout(const Duration(seconds: 6)), 5);
    expect(data.obsolete, false);
    expect(data.reads.length, 2);
  });
  test('missing bytes are an error, not silence', () async {
    data.fail = true;
    final r = await get(range: 'bytes=100-199');
    expect(r.statusCode, 502);
    expect(await body(r), isEmpty);
  });

  test('short reads carry on from where they stopped', () async {
    data.short = true;
    final r = await get(range: 'bytes=100-199');
    expect(r.statusCode, 206);
    expect(await body(r), data.bytes.sublist(100, 200));
    expect(data.reads, [(start: 100, end: 200), (start: 199, end: 200)]);
  });

  test('an empty read is an error, not an endless loop', () async {
    data.empty = true;
    final r = await get(range: 'bytes=100-199');
    expect(r.statusCode, 502);
    expect(await body(r), isEmpty);
    expect(data.reads.length, 1);
  });

  test('a read that ends after closing is thrown away', () async {
    data.blocked = Completer<void>();
    final pending = get()
        .then(body)
        .then<Object>((v) => v, onError: (Object _) => 'closed');
    await data.started.future;
    await server.close();
    data.blocked!.complete();
    await pending;
    await Future<void>.delayed(Duration.zero);
    expect(data.obsolete, true);
    expect(data.closed, true);
  });

  test('a different host cannot reuse a valid path', () async {
    final request = await client.getUrl(song);
    request.headers.set('Host', 'localhost:${song.port}');
    final response = await request.close();
    expect(response.statusCode, 404);
    await response.drain<void>();
    expect(data.reads, isEmpty);
  });

  test('one request too many ends the oldest, not the newest', () async {
    data.blocked = Completer<void>();
    final reads = <Future<Object>>[];
    for (var i = 0; i <= RangeServer.maxRequests; i++) {
      reads.add(
        get(range: 'bytes=0-4')
            .then(body)
            .then<Object>((b) => b.length, onError: (Object _) => 'closed'),
      );
      while (data.reads.length <= i) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }
    data.blocked!.complete();
    final [oldest, ...others] = await Future.wait(reads);
    expect(oldest, isNot(5));
    expect(others, everyElement(5));
  });

  test('only the newest request leads the download', () async {
    data.blocked = Completer<void>();
    final old = get(range: 'bytes=0-4').then(body);
    await data.started.future;
    expect(data.leads.single(), isTrue);
    final slow = get(range: 'bytes=0-9').then(body);
    while (data.reads.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect([for (final leads in data.leads) leads()], [false, true]);
    data.blocked!.complete();
    await Future.wait([old, slow]);
  });

  test('a second failure is reported after a good read', () async {
    final errors = <Object>[];
    final shaky = Fixture();
    final uri = server.add(shaky, onError: errors.add);
    for (final fail in [true, true, false, true]) {
      shaky.fail = fail;
      await (await get(uri: uri, range: 'bytes=0-4')).drain<void>();
    }
    expect(errors.length, 2);
  });

  test('two songs stream side by side', () async {
    final other = Fixture();
    other.bytes.fillRange(0, other.length, 9);
    final second = server.add(other);
    final both = await Future.wait([
      get().then(body),
      get(uri: second).then(body),
    ]);
    expect(both[0], data.bytes);
    expect(both[1], other.bytes);
  });

  test('removing a song leaves the others playing', () async {
    final other = Fixture();
    final second = server.add(other);
    await server.remove(second);
    expect(other.closed, isTrue);
    expect(data.closed, isFalse);
    final gone = await get(uri: second);
    expect(gone.statusCode, 404);
    await gone.drain<void>();
    expect(
      await body(await get(range: 'bytes=0-9')),
      data.bytes.sublist(0, 10),
    );
  });

  test('a busy song does not block another one', () async {
    data.blocked = Completer<void>();
    final stuck = [
      for (var i = 0; i < RangeServer.maxRequests; i++)
        get(range: 'bytes=0-4').then(body),
    ];
    while (data.reads.length < stuck.length) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final other = Fixture();
    final r = await get(range: 'bytes=0-4', uri: server.add(other));
    expect(await body(r), other.bytes.sublist(0, 5));
    data.blocked!.complete();
    await Future.wait(stuck);
  });

  test('reports a failing song once', () async {
    final errors = <Object>[];
    final bad = Fixture()..fail = true;
    final uri = server.add(bad, onError: errors.add);
    for (var i = 0; i < 2; i++) {
      await (await get(uri: uri)).drain<void>();
    }
    expect(errors, [isA<Problem>()]);
  });

  test('a player hanging up is not an error', () async {
    final errors = <Object>[];
    final slow = Fixture()..blocked = Completer<void>();
    final uri = server.add(slow, onError: errors.add);
    final socket = await Socket.connect('127.0.0.1', uri.port);
    socket.write(
      'GET ${uri.path} HTTP/1.1\r\nHost: 127.0.0.1:${uri.port}\r\n\r\n',
    );
    await slow.started.future;
    socket.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    slow.blocked!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(errors, isEmpty);
  });

  test('removing a song while it is read is not an error', () async {
    final errors = <Object>[];
    final slow = Fixture()..blocked = Completer<void>();
    final uri = server.add(slow, onError: errors.add);
    final pending = get(
      uri: uri,
    ).then(body).then<void>((_) {}, onError: (Object _) {});
    await slow.started.future;
    await server.remove(uri);
    slow.blocked!.completeError(const Problem('cancelled'));
    await pending;
    expect(errors, isEmpty);
  });
}
