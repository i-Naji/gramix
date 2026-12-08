import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';

import 'fake_client.dart';
import 'fake_player.dart';

const link = 'socks5://127.0.0.1:1080';

/// Notes the order of writes.
class _Order extends TestFlutterSecureStoragePlatform {
  _Order(FlutterSecureStoragePlatform old)
    : super((old as TestFlutterSecureStoragePlatform).data);
  final log = <String>[];

  /// Holds back or breaks the next write of a key.
  final slow = <String, Future<void>>{};

  final asked = <Map<String, String>>[];

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    asked.add(options);
    return super.read(key: key, options: options);
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    asked.add(options);
    log.add('+$key');
    await slow.remove(key);
    return super.write(key: key, value: value, options: options);
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) {
    asked.add(options);
    log.add('-$key');
    return super.delete(key: key, options: options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const store = FlutterSecureStorage();
  late FakeClient client;
  late int opened;
  late ProviderContainer box;
  late Playback audio;
  late Directory folder;

  Completer<void>? opening;
  tearDown(() => opening = null);

  Future<SessionController> start({
    String? proxy = link,
    String? held,
    String? halfway,
    FakeClient? telegram,
    Directory? data,
  }) async {
    FlutterSecureStorage.setMockInitialValues({
      'proxy': ?proxy,
      'held': ?held,
      'halfway': ?halfway,
    });
    client = telegram ?? FakeClient();
    opened = 0;
    audio = Playback(createPlayer: ControlledPlayer.new);
    if (data == null) {
      folder = await Directory.systemTemp.createTemp('gramix-session-');
      final mine = folder;
      addTearDown(() async {
        // The database still closes after its owner is gone.
        for (var tries = 1; ; tries++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          try {
            return await mine.delete(recursive: true).then((_) {});
          } on FileSystemException {
            if (tries == 10) rethrow;
          }
        }
      });
    }
    box = ProviderContainer(
      overrides: [
        playbackProvider.overrideWithValue(audio),
        credentialsProvider.overrideWithValue((id: '1234', hash: 'ab' * 16)),
        foldersProvider.overrideWithValue(
          () async => (data: folder.path, cache: folder.path),
        ),
        telegramOpenerProvider.overrideWithValue(() async {
          await opening?.future;
          opened++;
          return client;
        }),
      ],
    );
    addTearDown(box.dispose);
    final session = box.read(sessionProvider.notifier);
    await pumpEventQueue();
    return session;
  }

  SessionState now() => box.read(sessionProvider);

  Future<void> until(bool Function() done) async {
    for (var i = 0; !done() && i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  test('restores the saved proxy without connecting', () async {
    await start();
    expect(now().stage, SessionStage.signedOut);
    expect(now().proxy?.endpoint, '127.0.0.1:1080');
    expect(now().busy, isFalse);
    expect(opened, 0);
  });

  test('connects directly without a proxy', () async {
    final session = await start(proxy: null);
    expect(await session.connect(), isTrue);
    expect(client.proxy, isNull);
    expect(now().stage, SessionStage.signingIn);
    expect(await store.read(key: 'proxy'), isNull);
  });

  test('nothing can go online while a new proxy is being saved', () async {
    final session = await start(proxy: null, held: '1');
    final kept = _Order(FlutterSecureStoragePlatform.instance);
    FlutterSecureStoragePlatform.instance = kept;
    await session.useProxy(ProxySettings.parse(link));
    expect(kept.log.take(4), ['+held', '+proxies', '+proxy', '-held']);
  });

  test('Android may not wipe what it cannot read', () async {
    final session = await start(proxy: null, held: '1');
    final kept = _Order(FlutterSecureStoragePlatform.instance);
    FlutterSecureStoragePlatform.instance = kept;
    await session.useProxy(ProxySettings.parse(link));
    await session.signOut();
    expect(kept.log, containsAll(['+key', '-key']));
    expect({for (final o in kept.asked) o['resetOnError']}, {'false'});
  });

  group('direct check', () {
    test('connects by itself when no proxy is saved', () async {
      await start(proxy: null);
      expect((now().direct, now().busy), (Direct.works, false));
      expect(now().stage, SessionStage.signingIn);
      expect(now().ping, 42);
    });

    test('leaves the page usable while it runs', () async {
      final slow = FakeClient()..connecting = Completer();
      await start(proxy: null, telegram: slow);
      expect((now().direct, now().busy), (Direct.checking, false));
      slow.connecting!.complete(5);
      await pumpEventQueue();
      expect(now().direct, Direct.works);
    });

    test('says when Telegram cannot be reached', () async {
      final cut = FakeClient()..failure = const Unreachable();
      final session = await start(proxy: null, telegram: cut);
      expect((now().direct, now().busy), (Direct.blocked, false));
      expect((now().stage, now().issue), (SessionStage.signedOut, null));
      cut.failure = null;
      await session.checkDirect();
      expect(now().direct, Direct.works);
    });

    test('adding a proxy does not wait for the check', () async {
      final slow = FakeClient()..connecting = Completer();
      final session = await start(proxy: null, telegram: slow);
      client = FakeClient();
      expect(await session.useProxy(ProxySettings.parse(link)), isTrue);
      expect(slow.log, ['connect', 'close']);
      expect(client.proxy?['server'], '127.0.0.1');
      slow.connecting!.complete(5);
      await pumpEventQueue();
      expect(now().proxy?.endpoint, '127.0.0.1:1080');
      expect(now().direct, Direct.unknown);
    });

    test('a proxy waits until the failed check has closed', () async {
      final cut = FakeClient()
        ..failure = const Unreachable()
        ..closing = Completer();
      final session = await start(proxy: null, telegram: cut);
      client = FakeClient();
      final used = session.useProxy(ProxySettings.parse(link));
      await pumpEventQueue();
      expect(opened, 1);
      expect(client.log, isEmpty);
      cut.closing!.complete();
      expect(await used, isTrue);
      expect(opened, 2);
    });

    test('never runs with a saved proxy', () async {
      final session = await start();
      await session.checkDirect();
      expect((opened, now().direct), (0, Direct.unknown));
    });
  });

  test('a saved proxy we cannot read is not skipped', () async {
    final session = await start(proxy: 'https://nonsense');
    expect(await session.connect(), isFalse);
    expect(opened, 0);
    expect(now().issue, 'The saved proxy could not be read. Add it again.');
  });

  test('forgetting the proxy makes the next connection direct', () async {
    final session = await start();
    await session.connect();
    expect(client.proxy?['server'], '127.0.0.1');
    await session.forgetProxy();
    expect(now().proxy, isNull);
    expect(await store.read(key: 'proxy'), isNull);
    expect(await session.connect(), isTrue);
    expect(client.proxy, isNull);
  });

  test('connects, then follows telegram to ready', () async {
    final session = await start();
    expect(await session.connect(), isTrue);
    expect(now().stage, SessionStage.signingIn);
    expect(now().ping, 42);
    client.step('authorizationStateReady');
    expect(now().stage, SessionStage.ready);
  });

  test('a failed connect closes the client and keeps the proxy', () async {
    final session = await start();
    client.failure = const Problem('Proxy unavailable.');
    expect(await session.connect(), isFalse);
    expect(client.log, ['connect', 'close']);
    expect(now().stage, SessionStage.signedOut);
    expect(now().issue, 'Proxy unavailable.');
    expect(await store.read(key: 'proxy'), link);
  });

  test('a failed connect says why, also when it closes slowly', () async {
    final session = await start();
    client
      ..failure = const Problem('Proxy unavailable.')
      ..closing = (Completer()
        ..completeError(TimeoutException('slow'))
        ..future.ignore());
    expect(await session.connect(), isFalse);
    expect(now().issue, 'Proxy unavailable.');
    client.closing = null;
  });

  test('disconnect while connecting does not end in ready', () async {
    final session = await start();
    client.connecting = Completer();
    final wait = session.connect();
    await pumpEventQueue();
    expect(now().stage, SessionStage.connecting);
    await session.disconnect();
    client.authorization = {'@type': 'authorizationStateReady'};
    client.connecting!.complete(10);
    await wait;
    expect(now().stage, SessionStage.signedOut);
    expect(now().issue, isNull);
    expect(session.client, isNull);
    expect(client.log, contains('close'));
  });

  test(
    'sign out drops the database key only after telegram confirms',
    () async {
      final session = await start();
      await session.connect();
      client.step('authorizationStateReady');
      client.loggingOut = Completer();
      final wait = session.signOut();
      await pumpEventQueue();
      expect(await store.read(key: 'key'), isNotNull);
      final mark = File('${folder.path}/leaving');
      await until(mark.existsSync);
      client.loggingOut!.complete();
      await wait;
      expect(await store.read(key: 'key'), isNull);
      expect(await store.read(key: 'proxy'), isNotNull);
      expect(now().stage, SessionStage.signedOut);
    },
  );

  group('a sign out that Telegram does not confirm', () {
    Future<SessionController> leave() async {
      final session = await start();
      await session.connect();
      client.step('authorizationStateReady');
      client.loggingOut = Completer();
      final wait = session.signOut();
      expect(now().leaving, isTrue);
      await until(() => client.log.contains('logout'));
      client.loggingOut!.completeError(TimeoutException('slow'));
      expect(await wait, isTrue);
      return session;
    }

    test('goes on after a restart', () async {
      await leave();
      box.dispose();
      final session = Directory('${folder.path}/session')..createSync();
      await start(
        proxy: null,
        data: folder,
        telegram: FakeClient()
          ..authorization = {'@type': 'authorizationStateReady'},
      );
      await until(() => client.log.contains('logout'));
      await until(() => now().step == 'authorizationStateReady');
      expect(session.existsSync(), isFalse);
      expect(opened, 2);
    });

    test('is over before a new proxy connects', () async {
      await leave();
      box.dispose();
      final old = FakeClient()
        ..authorization = {'@type': 'authorizationStateLoggingOut'}
        ..ending = Completer();
      final session = await start(proxy: null, data: folder, telegram: old);
      await until(() => old.log.contains('gone'));
      client = FakeClient();
      final used = session.useProxy(ProxySettings.parse(link));
      for (var i = 0; i < 5; i++) {
        await pumpEventQueue();
      }
      expect(client.log, isEmpty);
      old.ending!.complete();
      expect(await used, isTrue);
      expect(client.key, isNotNull);
      expect(await store.read(key: 'key'), client.key);
    });
  });

  group('while a connection hangs', () {
    test('what was cancelled does not end what came after it', () async {
      final session = await start();
      client.connecting = Completer();
      final first = session.connect();
      await until(() => client.log.contains('connect'));
      await session.disconnect();
      final old = client.connecting!;
      client
        ..connecting = null
        ..hanging = Completer();
      unawaited(session.connect());
      await pumpEventQueue();
      old.complete(1);
      await first;
      expect(now().busy, isTrue);
      await session.cancel();
    });
  });

  test('a new sign-in step clears the last error', () async {
    final session = await start();
    await session.connect();
    client.failure = null;
    await session.run(() async => throw const Problem('Wrong code.'));
    expect(now().issue, 'Wrong code.');
    client.step('authorizationStateWaitPassword');
    expect(now().issue, isNull);
    await session.run(() async => throw const Problem('Too slow.'));
    client.changed!();
    expect(now().issue, 'Too slow.');
    client.step('authorizationStateWaitPassword');
    expect(now().issue, isNull);
  });
}
