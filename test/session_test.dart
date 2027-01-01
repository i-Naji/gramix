import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/saved_bytes.dart';

import 'fake_client.dart';
import 'fake_player.dart';
import 'songs.dart';

const link = 'socks5://127.0.0.1:1080';

/// Notes the order of writes.
class _Order extends TestFlutterSecureStoragePlatform {
  _Order(FlutterSecureStoragePlatform old)
    : super((old as TestFlutterSecureStoragePlatform).data);
  final log = <String>[];

  /// Holds back or breaks the next write of a key. With a minus in front, the
  /// next time it is deleted.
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
  }) async {
    asked.add(options);
    log.add('-$key');
    await slow.remove('-$key');
    return super.delete(key: key, options: options);
  }
}

/// Its old files were made with another key.
class _Locked extends FakeClient {
  Directory? old;
  @override
  Object? get failure =>
      old?.existsSync() ?? false ? const WrongKey() : super.failure;
}

/// A file that doesn't open the first few times.
class _Shut extends Library {
  _Shut(super.db);
  static int times = 0;
  bool closed = false;

  @override
  Future<SyncPoint> point() async {
    if (times == 0) return super.point();
    times--;
    throw Exception('full');
  }

  @override
  Future<void> close() {
    closed = true;
    return super.close();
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
  late File base;
  late List<Library> libraries;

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
    base = File('${folder.path}/library.sqlite');
    libraries = [];
    box = ProviderContainer(
      overrides: [
        playbackProvider.overrideWithValue(audio),
        credentialsProvider.overrideWithValue((id: '1234', hash: 'ab' * 16)),
        foldersProvider.overrideWithValue(
          () async => (data: folder.path, cache: folder.path),
        ),
        libraryOpenerProvider.overrideWithValue((folder) {
          final library = _Shut(LibraryDb(NativeDatabase(base)));
          libraries.add(library);
          return library;
        }),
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

    test('signing in waits for the check and connects once', () async {
      final slow = FakeClient()..connecting = Completer();
      final session = await start(proxy: null, telegram: slow);
      final sent = session.startSignIn(number: '+12025550123');
      await pumpEventQueue();
      expect(slow.log, ['connect']);
      slow.connecting!.complete(5);
      expect(await sent, isTrue);
      expect(slow.log, ['connect', 'setAuthenticationPhoneNumber']);
    });

    test('a failed check does not make sign in try twice', () async {
      final slow = FakeClient()..connecting = Completer();
      final session = await start(proxy: null, telegram: slow);
      final sent = session.startSignIn(number: '+12025550123');
      slow.connecting!.completeError(const Unreachable());
      expect(await sent, isFalse);
      expect(slow.log, ['connect', 'close']);
      expect(now().direct, Direct.blocked);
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

    test('a disconnect cancels a sign in that waits for it', () async {
      final slow = FakeClient()..connecting = Completer();
      final session = await start(proxy: null, telegram: slow);
      final sent = session.startSignIn(number: '+12025550123');
      await pumpEventQueue();
      await session.disconnect();
      slow.connecting!.complete(5);
      expect(await sent, isFalse);
      expect(slow.log, ['connect', 'close']);
      expect(now().stage, SessionStage.signedOut);
    });

    test('a sign in that waits for it can be cancelled', () async {
      final slow = FakeClient()..hanging = Completer();
      final session = await start(proxy: null, telegram: slow);
      final sent = session.startSignIn(number: '+12025550123');
      await pumpEventQueue();
      await session.cancel();
      expect(await sent, isFalse);
      expect((now().busy, now().issue), (false, null));
      client = FakeClient();
      expect(await session.startSignIn(number: '+12025550199'), isTrue);
      expect(slow.log, ['connect', 'close']);
    });

    test('a proxy takes the place of a sign in that waits for it', () async {
      final slow = FakeClient()..hanging = Completer();
      final session = await start(proxy: null, telegram: slow);
      final sent = session.startSignIn(number: '+12025550123');
      await pumpEventQueue();
      client = FakeClient();
      expect(await session.useProxy(ProxySettings.parse(link)), isTrue);
      expect(await sent, isFalse);
      expect(now().busy, isFalse);
      expect(client.log, ['connect']);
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
      await until(() => now().library != null);
      client.loggingOut = Completer();
      final wait = session.signOut();
      expect(now().leaving, isTrue);
      await until(() => client.log.contains('logout'));
      client.loggingOut!.completeError(TimeoutException('slow'));
      expect(await wait, isTrue);
      return session;
    }

    test('does not wait long without a connection', () async {
      final session = await start();
      await session.connect();
      client.step('authorizationStateReady');
      await until(() => now().library != null);
      client
        ..connection = 'connectionStateConnecting'
        ..loggingOut = Completer();
      final time = Stopwatch()..start();
      final wait = session.signOut();
      expect(now().trouble, 'Signing out…');
      expect(await wait.timeout(const Duration(seconds: 8)), isTrue);
      expect(time.elapsed.inSeconds, inInclusiveRange(2, 5));
      expect((now().library, now().leaving), (null, false));
    });

    test('is dropped when the next sign in reaches nobody', () async {
      final session = await leave();
      final data = Directory('${folder.path}/session')..createSync();
      client
        ..stuck = true
        ..log.clear()
        ..authorization = {'@type': 'authorizationStateLoggingOut'}
        ..failure = const Unreachable();
      final before = opened;
      expect(await session.startSignIn(number: '+989123456789'), isFalse);
      expect(client.log, isNot(contains('gone')));
      expect(opened, before + 1);
      expect(data.existsSync(), isFalse);
      expect(File('${folder.path}/leaving').existsSync(), isFalse);
      expect((now().direct, now().busy), (Direct.blocked, false));
    });

    test('still takes the account off the phone', () async {
      await leave();
      expect((now().library, now().leaving), (null, false));
      expect(now().stage, SessionStage.signedOut);
      expect(base.existsSync(), isFalse);
      expect(await store.read(key: 'key'), isNotNull);
      expect(File('${folder.path}/leaving').existsSync(), isTrue);
    });

    for (final (stuck, words) in [
      (false, 'is finished by the next sign in'),
      (true, 'does not hold up the next sign in'),
    ]) {
      test(words, () async {
        final session = await leave();
        final data = Directory('${folder.path}/session')..createSync();
        final key = await store.read(key: 'key');
        client
          ..stuck = stuck
          ..log.clear()
          ..authorization = {'@type': 'authorizationStateLoggingOut'};
        expect(await session.startSignIn(number: '+989123456789'), isTrue);
        expect(client.log, contains('gone'));
        expect(client.log.last, 'setAuthenticationPhoneNumber');
        expect(await store.read(key: 'key'), isNot(key));
        expect(data.existsSync(), isFalse);
        expect(File('${folder.path}/leaving').existsSync(), isFalse);
      });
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

  group('a restart in the middle of a sign in', () {
    test('goes on with the code, also through a proxy', () async {
      final session = await start();
      await session.startSignIn(number: '+989123456789');
      expect(await store.read(key: 'halfway'), isNull);
      client.step('authorizationStateWaitCode');
      await pumpEventQueue();
      expect(await store.read(key: 'halfway'), isNotNull);
      await start(
        halfway: '1',
        telegram: FakeClient()
          ..authorization = {'@type': 'authorizationStateWaitCode'},
      );
      await until(() => now().step == 'authorizationStateWaitCode');
      expect(client.proxies.single, isNotNull);
      expect(now().stage, SessionStage.signingIn);
    });

    test('is over once the account is open', () async {
      await start(halfway: '1');
      await until(() => now().online);
      client.step('authorizationStateWaitCode');
      client.step('authorizationStateReady');
      await until(() => now().library != null);
      expect(await store.read(key: 'halfway'), isNull);
      await box.read(sessionProvider.notifier).disconnect();
    });
  });

  group('while a connection hangs', () {
    final other = ProxySettings.parse('socks5://127.0.0.2:1080');
    Future<(SessionController, Future<bool>)> hang() async {
      final session = await start();
      client.hanging = Completer();
      final first = session.startSignIn(number: '+989123456789');
      await until(() => client.log.contains('connect'));
      expect(now().busy, isTrue);
      return (session, first);
    }

    test('another proxy can be used', () async {
      final (session, first) = await hang();
      expect(await session.useProxy(other), isTrue);
      expect(await first, isFalse);
      expect(client.proxy, other.parameters);
      expect(now().online, isTrue);
      expect(client.asked('setAuthenticationPhoneNumber'), isEmpty);
    });

    test('one that does not close in time holds up nothing', () async {
      final (session, first) = await hang();
      client.closing = Completer()
        ..completeError(TimeoutException('slow'))
        ..future.ignore();
      expect(await session.useProxy(other), isTrue);
      expect(await first, isFalse);
      expect(client.proxy, other.parameters);
      expect(now().online, isTrue);
      expect(await session.removeProxy(other), isTrue);
      expect((now().proxy, now().issue), (null, null));
      client.closing = null;
    });

    test('the proxy can be removed', () async {
      final (session, _) = await hang();
      expect(await session.removeProxy(now().proxy!), isTrue);
      expect((now().proxy, now().busy), (null, false));
      expect(now().proxies, isEmpty);
      expect(session.held, isTrue);
    });

    test('another number can be sent', () async {
      final (session, _) = await hang();
      expect(await session.startSignIn(number: '+989000000000'), isTrue);
      expect(
        client.asked('setAuthenticationPhoneNumber').single['phone_number'],
        '+989000000000',
      );
    });

    test('it can be cancelled without an error', () async {
      final (session, first) = await hang();
      await session.cancel();
      expect(await first, isFalse);
      expect((now().busy, now().issue), (false, null));
      expect(now().proxy, isNotNull);
    });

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

  test('the start of a sign in that can not be opened begins again', () async {
    final session = await start(telegram: _Locked());
    final files = Directory('${folder.path}/session')..createSync();
    (client as _Locked).old = files;
    await store.write(key: 'key', value: 'old');
    expect(await session.connect(), isTrue);
    expect((opened, files.existsSync()), (2, false));
    expect(client.key, isNot('old'));
    expect(await store.read(key: 'key'), client.key);
    expect(now().stage, SessionStage.signingIn);
  });

  test('the log still tells why a sign in did not work before', () async {
    final session = await start();
    final log = box.read(eventLogProvider);
    client.failure = const Unreachable();
    expect(await session.connect(), isFalse);
    log.add('pingProxy, error 400');
    client.failure = null;
    expect(await session.connect(), isTrue);
    expect(now().stage, SessionStage.signingIn);
    expect(log.lines.single, contains('pingProxy'));
    await session.disconnect();
  });

  test('a login that is replaced is gone before the next one', () async {
    folder = await Directory.systemTemp.createTemp('gramix-session-');
    final mine = folder;
    addTearDown(() => mine.delete(recursive: true));
    final files = Directory('${folder.path}/session')..createSync();
    final closing = Completer<void>();
    // It checks the direct way by itself, which no other action waits for.
    final session = await start(
      proxy: null,
      data: folder,
      telegram: _Locked()
        ..old = files
        ..closing = closing,
    );
    await until(() => client.log.contains('close'));
    final old = client.key;
    final kept = _Order(FlutterSecureStoragePlatform.instance);
    FlutterSecureStoragePlatform.instance = kept;
    final deleting = Completer<void>();
    kept.slow['-key'] = deleting.future;
    final next = session.useProxy(
      ProxySettings.parse('socks5://127.0.0.1:1080'),
    );
    await pumpEventQueue();
    client.closing = null;
    closing.complete();
    await until(() => kept.log.contains('-key'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(opened, 1);
    deleting.complete();
    expect(await next, isTrue);
    expect((opened, files.existsSync()), (2, false));
    expect(client.key, isNot(old));
    expect(await store.read(key: 'key'), client.key);
    await session.disconnect();
  });

  test('nothing is replaced while the songs can not be looked for', () async {
    final session = await start(telegram: _Locked());
    final files = Directory('${folder.path}/session')..createSync();
    (client as _Locked).old = files;
    await store.write(key: 'key', value: 'old');
    await Process.run('chmod', ['311', folder.path]);
    final connected = await session.connect();
    await Process.run('chmod', ['755', folder.path]);
    expect(connected, isFalse);
    expect((opened, files.existsSync()), (1, true));
    expect(await store.read(key: 'key'), 'old');
  }, skip: Platform.isWindows);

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

  test('a request that gets no answer suggests a proxy', () async {
    final session = await start(proxy: null);
    client.answer = TimeoutException('slow');
    expect(await session.startSignIn(number: '+12025550123'), isFalse);
    expect(now().issue, contains('proxy'));
    expect(now().busy, isFalse);
  });

  test('a number given up while a QR code ends is not sent', () async {
    final session = await start();
    client.authorization = {'@type': qrStep};
    client.loggingOut = Completer();
    final first = session.startSignIn(number: '+989123456789');
    await until(() => client.log.contains('logout'));
    await session.cancel();
    client.authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
    client.loggingOut!.complete();
    await first;
    expect(client.asked('setAuthenticationPhoneNumber'), isEmpty);
    expect(now().busy, isFalse);
    expect(await session.startSignIn(number: '+989120000000'), isTrue);
    expect(client.asked('setAuthenticationPhoneNumber'), hasLength(1));
  });

  test('a number is sent also after a QR code was asked for', () async {
    final session = await start();
    final old = client
      ..authorization = {
        '@type': 'authorizationStateWaitOtherDeviceConfirmation',
        'link': 'tg://login?token=x',
      };
    await session.connect();
    client = FakeClient();
    expect(await session.startSignIn(number: '+12025550123'), isTrue);
    expect(old.log, ['connect', 'logout', 'close']);
    expect(client.log, ['connect', 'setAuthenticationPhoneNumber']);
  });

  test(
    'a new number replaces one from before the connection was lost',
    () async {
      final session = await start();
      client.authorization = {'@type': 'authorizationStateWaitCode'};
      await session.startSignIn(number: '+12025550123');
      expect(client.asked('setAuthenticationPhoneNumber'), hasLength(1));
    },
  );

  test('qr and phone sign in send the right first request', () async {
    final session = await start();
    await session.startSignIn();
    expect(client.log.last, 'requestQrCodeAuthentication');
    await session.startSignIn(number: '+12025550123');
    expect(client.log.last, 'setAuthenticationPhoneNumber');
  });

  group('staying offline', () {
    Future<SessionController> ready() async {
      final session = await start();
      client
        ..authorization = {'@type': 'authorizationStateReady'}
        ..fresh = song(1).withFile(5);
      await session.connect();
      await until(() => now().library != null);
      return session;
    }

    test('without its proxy, a song does not connect', () async {
      final session = await ready();
      await session.removeProxy(now().proxy!);
      await expectLater(
        session.playableFrom(song(1)).open(),
        throwsA(isA<NoConnection>()),
      );
      expect((opened, session.held), (1, true));
      expect(await store.read(key: 'held'), isNotNull);
      expect(await session.connect(), isTrue);
      expect((opened, client.proxy, session.held), (2, null, false));
      expect(await store.read(key: 'held'), isNull);
    });

    test('a song asked for while the proxy goes does not connect', () async {
      final session = await ready();
      client.closing = Completer();
      final removed = session.removeProxy(now().proxy!);
      await until(() => client.log.contains('close'));
      await expectLater(
        session.playableFrom(song(1)).open(),
        throwsA(isA<NoConnection>()),
      );
      client.closing!.complete();
      expect(await removed, isTrue);
      expect(opened, 1);
      expect(await store.read(key: 'proxy'), isNull);
    });

    test('the next launch stays offline too', () async {
      await start(proxy: null, held: '1');
      expect((opened, now().direct), (0, Direct.unknown));
    });

    test('a new proxy ends it', () async {
      final session = await start(proxy: null, held: '1');
      expect(await session.useProxy(ProxySettings.parse(link)), isTrue);
      expect((opened, session.held), (1, false));
      expect(client.proxy?['server'], '127.0.0.1');
    });

    test('a proxy that did not answer is still there next time', () async {
      final session = await start(proxy: null, held: '1');
      client.failure = const Problem('Proxy unavailable.');
      expect(await session.useProxy(ProxySettings.parse(link)), isFalse);
      expect(await store.read(key: 'proxy'), ProxySettings.parse(link).link);
    });

    test('a cover never connects', () async {
      final session = await start();
      expect(await session.cover(song(1)), isNull);
      expect(opened, 0);
    });

    test('a failed connect is no fault of the song', () async {
      final session = await ready();
      await session.disconnect();
      client.failure = const Problem('Proxy unavailable.');
      await expectLater(
        session.playableFrom(song(1)).open(),
        throwsA(
          isA<NoConnection>().having(
            (e) => e.message,
            'message',
            'Proxy unavailable.',
          ),
        ),
      );
    });
  });

  group('library', () {
    Future<SessionController> ready() async {
      final session = await start();
      client.authorization = {'@type': 'authorizationStateReady'};
      client.has([song(2), song(1)]);
      await session.connect();
      await until(() => now().library?.status.value.stage == IndexStage.done);
      return session;
    }

    test('fills once signed in, and not before', () async {
      final session = await start();
      client.has([song(1)]);
      await session.connect();
      await pumpEventQueue();
      expect(now().library, isNull);
      expect(client.log, isNot(contains('history 1 0')));
      client.step('authorizationStateReady');
      await until(() => now().library?.status.value.stage == IndexStage.done);
      expect(client.log.where((l) => l == 'history 1 0'), hasLength(1));
      await session.disconnect();
    });

    test('disconnect keeps the songs on screen', () async {
      final session = await ready();
      await session.disconnect();
      expect(now().stage, SessionStage.offline);
      expect(await now().library!.library.count().first, 2);
      await session.connect();
      expect(now().stage, SessionStage.ready);
      expect(libraries, hasLength(1));
    });

    test('disconnect does not wait for a page', () async {
      final session = await ready();
      await session.disconnect();
      client.paging = Completer();
      await session.connect();
      await until(() => client.askedPages.length == 1);
      await session.disconnect().timeout(const Duration(seconds: 2));
      expect(now().stage, SessionStage.offline);
    });

    test('sign out deletes it', () async {
      final session = await ready();
      expect(base.existsSync(), isTrue);
      await session.signOut();
      expect(base.existsSync(), isFalse);
    });

    test('sign out clears the log, also of what comes late', () async {
      final session = await ready();
      final log = box.read(eventLogProvider)..add('opens');
      final closing = client.closing = Completer();
      final left = session.signOut();
      await until(() => client.log.contains('close'));
      log.add('connection: Connecting');
      closing.complete();
      await left;
      expect(log.lines, isEmpty);
      expect(File('${folder.path}/log.txt').existsSync(), isFalse);
    });

    test('a new sign in waits until the last account is gone', () async {
      final session = await ready();
      client.closing = Completer();
      client.step('authorizationStateClosed');
      int connects() => client.log.where((l) => l == 'connect').length;
      final before = connects();
      client.authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
      final next = session.connect();
      await until(() => client.log.contains('close'));
      await pumpEventQueue();
      expect(connects(), before);
      client.closing!.complete();
      client.closing = null;
      await next;
      expect(connects(), before + 1);
      expect(base.existsSync(), isFalse);
      await session.disconnect();
    });

    test('a second sign out does not wait for the first forever', () async {
      final session = await start(proxy: null);
      await until(() => session.client != null);
      client.step('authorizationStateReady');
      await until(() => now().library != null);
      client.closing = Completer();
      client.step('authorizationStateClosed');
      await until(() => client.log.contains('close'));
      final check = session.checkDirect();
      final out = session.signOut();
      await pumpEventQueue();
      client.closing!.complete();
      client.closing = null;
      await Future.wait([check, out]).timeout(const Duration(seconds: 3));
      expect(now().stage, SessionStage.signedOut);
    });

    test('the end of an account does not free a new sign in', () async {
      final session = await ready();
      client.closing = Completer();
      client.step('authorizationStateClosed');
      client.authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
      client.connecting = Completer();
      final next = session.connect();
      await until(() => client.log.contains('close'));
      client.closing!.complete();
      client.closing = null;
      await until(() => client.log.last == 'connect');
      await pumpEventQueue();
      expect(now().busy, isTrue);
      client.connecting!.complete(1);
      expect(await next, isTrue);
      await session.disconnect();
    });

    test(
      'sign out forgets how lists were sorted and how fast chats play',
      () async {
        final session = await ready();
        final settings = box.read(settingsProvider.notifier);
        await settings.set('posts', true);
        await settings.set('order chat 1', 'views');
        await settings.set(speedKey(1), 1.5);
        final file = File('${folder.path}/settings.json');
        expect(file.readAsStringSync(), contains('speed 1'));
        await session.signOut();
        expect(file.readAsStringSync(), '{"posts":true}');
      },
    );

    test('sign out works offline too', () async {
      final session = await ready();
      await session.disconnect();
      final data = Directory('${folder.path}/session')..createSync();
      final media = Directory('${folder.path}/media')..createSync();
      final saved = File('${folder.path}/songs/a.mp3')
        ..createSync(recursive: true);
      expect(await session.signOut(), isTrue);
      expect(saved.existsSync(), isFalse);
      expect(client.log, isNot(contains('logout')));
      expect(base.existsSync(), isFalse);
      expect((data.existsSync(), media.existsSync()), (false, false));
      expect(await store.read(key: 'key'), isNull);
      expect(await store.read(key: 'proxy'), link);
      expect(now().stage, SessionStage.signedOut);
    });

    test('a session closed from another device deletes it', () async {
      final session = await ready();
      client.step('authorizationStateClosed');
      await until(() => now().issue != null);
      expect(now().issue, 'You were signed out on another device.');
      expect(now().stage, SessionStage.signedOut);
      expect(session.client, isNull);
      expect(base.existsSync(), isFalse);
    });

    test('songs of an account that is gone never reach the next', () async {
      final session = await ready();
      await session.disconnect();
      await File('${folder.path}/queue.json').writeAsString('{}');
      client.authorization = {'@type': 'authorizationStateWaitPhoneNumber'};
      await session.connect();
      expect(now().library, isNull);
      expect(now().stage, SessionStage.signingIn);
      expect(base.existsSync(), isFalse);
      expect(File('${folder.path}/queue.json').existsSync(), isFalse);
      await session.disconnect();
    });

    test('whose login can not be opened is kept until the sign out', () async {
      folder = await Directory.systemTemp.createTemp('gramix-session-');
      final mine = folder;
      addTearDown(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await mine.delete(recursive: true);
      });
      final old = Library(
        LibraryDb(NativeDatabase(File('${folder.path}/library.sqlite'))),
      );
      await old.save([song(1)]);
      await old.close();
      final files = Directory('${folder.path}/session')..createSync();
      final session = await start(
        data: folder,
        telegram: _Locked()..old = files,
      );
      await until(() => now().issue != null);
      expect(now().issue, contains('Sign out in the settings'));
      expect(now().stage, SessionStage.offline);
      expect((opened, files.existsSync()), (1, true));
      expect(await now().library!.library.page(), hasLength(1));
      expect(await session.signOut(), isTrue);
      expect((files.existsSync(), base.existsSync()), (false, false));
      expect(await session.connect(), isTrue);
      expect(now().stage, SessionStage.signingIn);
    });

    group('that does not open', () {
      Future<void> closed(int times, {bool locked = false}) async {
        folder = await Directory.systemTemp.createTemp('gramix-session-');
        final mine = folder;
        addTearDown(() async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await mine.delete(recursive: true);
        });
        final old = Library(
          LibraryDb(NativeDatabase(File('${folder.path}/library.sqlite'))),
        );
        await old.save([song(1)]);
        await old.close();
        _Shut.times = times;
        final files = Directory('${folder.path}/session');
        if (locked) files.createSync();
        await start(
          data: folder,
          telegram: (_Locked()..old = files)
            ..authorization = {'@type': 'authorizationStateReady'}
            ..has([song(1)]),
        );
      }

      test('gets a second try', () async {
        await closed(1);
        await until(() => now().library != null);
        expect((libraries.first as _Shut).closed, isTrue);
        expect(await now().library!.library.page(), hasLength(1));
        await box.read(sessionProvider.notifier).disconnect();
      });

      test('is kept, also when the login does not open either', () async {
        await closed(2, locked: true);
        await until(() => now().issue?.contains('your login') ?? false);
        expect(now().issue, isNot(contains('settings')));
        expect((opened, base.existsSync()), (1, true));
        expect(Directory('${folder.path}/session').existsSync(), isTrue);
      });

      test('leaves the account open, and is tried again there', () async {
        await closed(2);
        await until(() => now().stage == SessionStage.ready);
        await until(() => now().library != null);
        expect(libraries.map((l) => (l as _Shut).closed), [true, true, false]);
        expect(await now().library!.library.page(), hasLength(1));
        await box.read(sessionProvider.notifier).disconnect();
      });
    });

    group('that is damaged', () {
      Future<SessionController> broken() async {
        folder = await Directory.systemTemp.createTemp('gramix-session-');
        final mine = folder;
        addTearDown(() => mine.delete(recursive: true));
        File(
          '${folder.path}/library.sqlite',
        ).writeAsStringSync('not a library ' * 2000);
        return start(
          proxy: null,
          data: folder,
          telegram: FakeClient()
            ..authorization = {'@type': 'authorizationStateReady'}
            ..has([song(2), song(1)]),
        );
      }

      IndexStage? stage() => now().library?.status.value.stage;

      test('says so and does not ask to sign in', () async {
        final session = await broken();
        await until(() => stage() == IndexStage.damaged);
        expect(now().stage, isNot(SessionStage.signedOut));
        await until(() => now().stage == SessionStage.ready);
        await pumpEventQueue();
        expect(stage(), IndexStage.damaged);
        expect(base.existsSync(), isTrue);
        await session.disconnect();
      });

      test('can be made again', () async {
        final session = await broken();
        await until(() => now().stage == SessionStage.ready);
        await session.replaceLibrary();
        await until(() => stage() == IndexStage.done);
        final songs = await now().library!.library.page();
        expect([for (final s in songs) s.title], ['Song 2', 'Song 1']);
        await session.disconnect();
      });

      test('can be made again before there is a connection', () async {
        opening = Completer();
        final session = await broken();
        await until(() => stage() == IndexStage.damaged);
        await session.replaceLibrary();
        expect(stage(), IndexStage.idle);
        opening!.complete();
        await until(() => stage() == IndexStage.done);
        await session.disconnect();
      });
    });

    test('a failed sign out keeps it', () async {
      final session = await ready();
      final log = box.read(eventLogProvider)..add('logOut, error 500');
      client.loggingOut = Completer();
      final done = session.signOut();
      await until(() => client.log.contains('logout'));
      client.loggingOut!.completeError(const Problem('No.'));
      expect(await done, isFalse);
      expect(base.existsSync(), isTrue);
      expect(now().stage, SessionStage.offline);
      expect(now().issue, 'No.');
      expect(log.lines.last, contains('logOut'));
    });
  });

  group('saved queue', () {
    File file() => File('${folder.path}/queue.json');

    Future<SessionController> playing() async {
      final session = await start();
      await session.connect();
      client.step('authorizationStateReady');
      await until(() => session.keepsQueue);
      await audio.playAll(Shelf().songs('AB'));
      return session;
    }

    test('disconnect pauses it and keeps it on screen', () async {
      final session = await playing();
      await session.disconnect();
      expect(audio.mediaItem.value?.title, 'A');
      expect(audio.playbackState.value.playing, isFalse);
      expect(audio.playQueue.value.entries, hasLength(2));
    });

    test('sign out removes it', () async {
      final session = await playing();
      expect(await session.signOut(), isTrue);
      expect(file().existsSync(), isFalse);
      expect(audio.mediaItem.value, isNull);
      expect(audio.playQueue.value.current, isNull);
    });

    test('a session closed from another device removes it', () async {
      final session = await playing();
      client.step('authorizationStateClosed');
      await until(() => client.log.contains('close'));
      expect(session.client, isNull);
      expect(file().existsSync(), isFalse);
    });
  });

  group('the next launch', () {
    /// Signs in, plays a song and closes the app.
    Future<void> before({String? proxy}) async {
      final session = await start(proxy: proxy);
      client.has([song(1)]);
      if (session.client == null) await session.connect();
      client.step('authorizationStateReady');
      await until(() => now().library?.status.value.stage == IndexStage.done);
      await until(() => session.keepsQueue);
      await audio.playAll(Shelf().songs('AB'));
      await session.disconnect();
      box.dispose();
      await until(() => File('${folder.path}/queue.json').existsSync());
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    FakeClient signedIn() =>
        FakeClient()..authorization = {'@type': 'authorizationStateReady'};

    test('the queue goes on with the list it came from', () async {
      final session = await start();
      client.has([for (var i = 9; i > 0; i--) song(i)]);
      await session.connect();
      client.step('authorizationStateReady');
      await until(() => now().library?.status.value.stage == IndexStage.done);
      await until(() => session.keepsQueue);
      const list = SongList(Within(chat: 1));
      final sound = Shelf().song('A').open;
      await audio.playAll(
        [
          for (final i in [8, 7]) (song: song(i), open: sound, cover: null),
        ],
        source: (after, {required shuffled, required backwards}) async =>
            throw const Problem('Not now.'),
        list: list,
      );
      await session.disconnect();
      box.dispose();
      await until(() => File('${folder.path}/queue.json').existsSync());
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await start(telegram: signedIn(), data: folder);
      await until(() => audio.playQueue.value.entries.length == 8);
      expect(
        [for (final e in audio.playQueue.value.entries) e.item.song.title],
        [for (var i = 8; i >= 1; i--) 'Song $i'],
      );
    });

    test('a proxy chosen while it reconnects is the only way out', () async {
      await before();
      opening = Completer();
      final session = await start(
        proxy: null,
        telegram: signedIn(),
        data: folder,
      );
      await until(() => now().library != null);
      await pumpEventQueue();
      final used = session.useProxy(ProxySettings.parse(link));
      await pumpEventQueue();
      opening!.complete();
      expect(await used, isTrue);
      await pumpEventQueue();
      expect(client.proxies, isNotEmpty);
      expect(client.proxies, everyElement(isNotNull));
      expect(now().proxy?.link, ProxySettings.parse(link).link);
    });

    test('a slow keychain leaves no time for a direct connection', () async {
      await before();
      opening = Completer();
      final session = await start(
        proxy: null,
        telegram: signedIn(),
        data: folder,
      );
      await until(() => now().library != null);
      await pumpEventQueue();
      final kept = _Order(FlutterSecureStoragePlatform.instance);
      FlutterSecureStoragePlatform.instance = kept;
      final write = Completer<void>();
      kept.slow['held'] = write.future;
      final used = session.useProxy(ProxySettings.parse(link));
      expect(kept.log, ['+held']);
      opening!.complete();
      await pumpEventQueue();
      expect(client.proxies, isEmpty);
      write.complete();
      expect(await used, isTrue);
      expect(client.proxies, everyElement(isNotNull));
    });

    test('a proxy that could not be saved is never skipped', () async {
      final session = await start(proxy: null, held: '1');
      final kept = _Order(FlutterSecureStoragePlatform.instance);
      FlutterSecureStoragePlatform.instance = kept;
      kept.slow['proxy'] = Future.error(Exception('full'))..ignore();
      expect(await session.useProxy(ProxySettings.parse(link)), isFalse);
      expect(session.held, isTrue);
      expect(await store.read(key: 'held'), isNotNull);
      expect(client.proxies, isEmpty);
      expect(await session.connect(), isTrue);
      expect(client.proxies, everyElement(isNotNull));
      expect(await store.read(key: 'proxy'), ProxySettings.parse(link).link);
    });

    test('the last song comes back at the speed of its chat', () async {
      await before();
      File(
        '${folder.path}/settings.json',
      ).writeAsStringSync('{"speed ${Shelf().song('A').song.chatId}":1.5}');
      await start(proxy: null, telegram: signedIn(), data: folder);
      await until(() => audio.mediaItem.value != null);
      expect(audio.speed.value, 1.5);
    });

    test('an expired account has no player to bring back either', () async {
      await before();
      opening = Completer();
      await start(proxy: null, data: folder);
      await until(() => audio.mediaItem.value != null);
      final old = audio.closed!;
      await audio.stop();
      opening!.complete();
      await until(() => now().library == null);
      await pumpEventQueue();
      audio.bringBack(old);
      expect(audio.mediaItem.value, isNull);
    });

    test('an account that left has no player to bring back', () async {
      await before();
      final session = await start(
        proxy: null,
        telegram: signedIn(),
        data: folder,
      );
      await until(() => audio.mediaItem.value != null);
      final old = audio.closed!;
      await audio.stop();
      expect(await session.signOut(), isTrue);
      audio.bringBack(old);
      expect(audio.mediaItem.value, isNull);
    });

    test('a sign out that was cut off is finished first', () async {
      await before();
      final songs = File('${folder.path}/songs/a.mp3')
        ..createSync(recursive: true);
      opening = Completer();
      final settings = File('${folder.path}/settings.json')
        ..writeAsStringSync('{"order liked":"title"}');
      final mark = File('${folder.path}/leaving')..createSync();
      await start(proxy: null, data: folder);
      await until(() => now().stage != SessionStage.restoring);
      await until(() => !songs.existsSync());
      expect(now().library, isNull);
      expect(File('${folder.path}/queue.json').existsSync(), isFalse);
      await until(() => settings.readAsStringSync() == '{}');
      expect(mark.existsSync(), isFalse);
      opening!.complete();
      await pumpEventQueue();
    });

    test('shows the library and the last song before it connects', () async {
      await before();
      final slow = signedIn();
      final seen = <SessionStage>[];
      await start(proxy: null, telegram: slow, data: folder);
      box.listen(sessionProvider, (_, s) => seen.add(s.stage));
      await until(() => now().library != null);
      expect(audio.mediaItem.value?.title, 'A');
      await until(() => now().stage == SessionStage.ready);
      expect(slow.waited, isFalse);
      expect(seen, isNot(contains(SessionStage.signedOut)));
      expect(seen, isNot(contains(SessionStage.signingIn)));
      await until(() => now().ping == 42);
    });

    test('connects through the saved proxy by itself', () async {
      await before(proxy: link);
      await start(telegram: signedIn(), data: folder);
      await until(() => now().stage == SessionStage.ready);
      expect(client.proxy?['server'], '127.0.0.1');
    });

    test('stays closed when the saved proxy cannot be read', () async {
      await before(proxy: link);
      await start(
        proxy: 'https://nonsense',
        telegram: signedIn(),
        data: folder,
      );
      await until(() => now().library != null);
      await pumpEventQueue();
      expect(opened, 0);
      expect(now().stage, SessionStage.offline);
      expect(now().issue, contains('proxy'));
    });

    test('a saved song plays without a connection', () async {
      await before(proxy: link);
      File('${folder.path}/songs/u1-1.mp3').writeAsStringSync('music');
      final kept = Library(LibraryDb(NativeDatabase(base)));
      await kept.wantSaved([song(1).uniqueId]);
      await kept.saved('u1-1', name: 'u1-1.mp3');
      await kept.close();
      final session = await start(
        proxy: 'https://nonsense',
        telegram: signedIn(),
        data: folder,
      );
      await until(() => now().library != null);
      final bytes = await session.playableFrom(song(1)).open() as SavedBytes;
      expect(await bytes.completePath(), endsWith('/songs/u1-1.mp3'));
      expect(utf8.decode(await bytes.read(1, 4, () => true)), 'usi');
      expect(opened, 0);
    });

    test('a failed connect keeps the songs and tries again on play', () async {
      await before();
      final cut = signedIn()..failure = const Problem('No.');
      final session = await start(proxy: null, telegram: cut, data: folder);
      await until(() => now().issue != null);
      expect(now().stage, SessionStage.offline);
      expect(now().library, isNotNull);
      cut
        ..failure = null
        ..fresh = song(1).withFile(5);
      await session.playableFrom(song(1)).open();
      expect(now().stage, SessionStage.ready);
      expect(now().issue, isNull);
    });

    test('an account that was removed elsewhere has to sign in', () async {
      await before();
      await start(proxy: null, telegram: FakeClient(), data: folder);
      await until(() => now().stage == SessionStage.signingIn);
      expect(now().library, isNull);
      expect(audio.mediaItem.value, isNull);
      expect(base.existsSync(), isFalse);
    });
  });

  group('saved proxies', () {
    final other = ProxySettings.parse('socks5://10.0.0.1:1080');
    List<String> list() => [for (final p in now().proxies) p.endpoint];

    test('the one in use is in the list from the start', () async {
      await start();
      expect(list(), ['127.0.0.1:1080']);
    });

    test('a new one is added, and turning it off keeps it', () async {
      final session = await start();
      await session.useProxy(other);
      expect(list(), ['127.0.0.1:1080', '10.0.0.1:1080']);
      await session.useProxy(other);
      expect(list(), hasLength(2));
      await session.forgetProxy();
      expect((now().proxy, list().length), (null, 2));
      expect(await store.read(key: 'proxies'), contains('10.0.0.1'));
    });

    test('removing the one in use stops using it', () async {
      final session = await start();
      await session.useProxy(other);
      await session.removeProxy(other);
      expect(now().proxy, isNull);
      expect(list(), ['127.0.0.1:1080']);
      expect(await store.read(key: 'proxy'), isNull);
    });
  });
}
