import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/event_log.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:tdlib/td_raw.dart';

void main() {
  for (final name in ['SOCKS5', 'HTTP', 'MTProxy']) {
    final minimum = switch (name) {
      'SOCKS5' => 1,
      'HTTP' => 8,
      _ => 64,
    };
    test(
      'native TDLib uses the local $name endpoint and stops on rejection',
      () async {
        final folder = await Directory.systemTemp.createTemp('gramix-test-');
        final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final hello = Completer<List<int>>();
        final sockets = <Socket>[];
        proxy.listen((s) {
          sockets.add(s);
          final data = <int>[];
          s.listen((bytes) {
            data.addAll(bytes);
            if (data.length >= minimum) {
              if (!hello.isCompleted) {
                hello.complete(data);
              }
              s.destroy(); // Never forward traffic. No Telegram credentials or account.
            }
          }, onError: (Object _) {});
        });
        final tg = await Telegram.open();
        addTearDown(() async {
          await tg.close();
          await Tdlib.instance?.close();
          for (final s in sockets) {
            s.destroy();
          }
          await proxy.close();
          await folder.delete(recursive: true);
        });
        final calls = <String>[];
        final p = parseProxy(switch (name) {
          'SOCKS5' => 'socks5://127.0.0.1:${proxy.port}',
          'HTTP' => 'http://127.0.0.1:${proxy.port}',
          _ =>
            'tg://proxy?server=127.0.0.1&port=${proxy.port}&secret=11111111111111111111111111111111',
        });
        await expectLater(
          startRoute(
            (r) async {
              calls.add(r['@type'] as String);
              return tg.call(r);
            },
            p,
            {
              '@type': 'setTdlibParameters',
              'database_directory': folder.path,
              'database_encryption_key': newKey(),
              'use_file_database': true,
              'api_id': 123456,
              'api_hash': '00000000000000000000000000000000',
              'system_language_code': 'en',
              'device_model': 'Offline test',
              'application_version': '0.1',
            },
          ),
          throwsA(anyOf(isA<Problem>(), isA<TimeoutException>())),
        );
        expect(
          calls,
          containsAllInOrder([
            'addProxy',
            'getProxies',
            'pingProxy',
            'setNetworkType',
          ]),
        );
        final greeting = await hello.future.timeout(
          const Duration(seconds: 15),
        );
        if (name == 'HTTP') {
          expect(String.fromCharCodes(greeting.take(8)), 'CONNECT ');
        } else if (name == 'SOCKS5') {
          expect(greeting.first, 5);
        } else {
          expect(greeting.length, greaterThanOrEqualTo(64));
        }
        expect(
          (await tg.call({'@type': 'getAuthorizationState'}))['@type'],
          'authorizationStateWaitPhoneNumber',
        );
        expect(tg.state, 'authorizationStateWaitPhoneNumber');
      },
      skip: !(Platform.isLinux || Platform.isMacOS),
      timeout: const Timeout(Duration(seconds: 40)),
    );
  }

  test('native TDLib says that a key is wrong, and keeps the files', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-test-');
    addTearDown(() async {
      await Tdlib.instance?.close();
      await folder.delete(recursive: true);
    });
    final right = newKey();
    final log = EventLog(() async => File('${folder.path}/log.txt'));
    addTearDown(log.dispose);
    for (final key in [right, newKey(), right]) {
      final tg = await Telegram.open(log: log);
      unawaited(
        tg.client.raw
            .invoke({
              '@type': 'setNetworkType',
              'type': {'@type': 'networkTypeNone'},
            })
            .then((_) {}, onError: (Object _) {}),
      );
      final opened = tg.call({
        '@type': 'setTdlibParameters',
        'database_directory': folder.path,
        'database_encryption_key': key,
        'use_file_database': true,
        'api_id': 123456,
        'api_hash': '00000000000000000000000000000000',
        'system_language_code': 'en',
        'device_model': 'Offline test',
        'application_version': '0.1',
      });
      key == right
          ? expect((await opened)['@type'], 'ok')
          : await expectLater(opened, throwsA(isA<WrongKey>()));
      await tg.close();
    }
    final said = [for (final l in log.lines) l.substring(21)];
    expect(said, contains('setTdlibParameters, error 401'));
    expect(log.lines.join(), isNot(contains(folder.path)));
    expect(log.lines.join(), isNot(contains('encryption')));
  }, skip: !(Platform.isLinux || Platform.isMacOS));

  test('native TDLib is heard again after its receiver stopped', () async {
    final transport = _Breaking();
    await Tdlib.start(transport: transport, logVerbosityLevel: 0);
    final tg = await Telegram.open();
    addTearDown(() async {
      await tg.close();
      await Tdlib.instance?.close();
    });
    const ask = {'@type': 'getAuthorizationState'};
    expect(await tg.call(ask), isNotEmpty);
    transport.deaf = true;
    final lost = expectLater(
      tg.call({'@type': 'getOption', 'name': 'version'}),
      throwsA(isA<TimeoutException>()),
    );
    await pumpEventQueue();
    await transport.breakOff();
    await lost;
    final answers = await Future.wait([tg.call(ask), tg.call(ask)]);
    expect(answers.last['@type'], 'authorizationStateWaitTdlibParameters');
    expect(Tdlib.instance!.isReceiving, isTrue);
    expect(transport.starts, 2);
  }, skip: !(Platform.isLinux || Platform.isMacOS));

  test('native TDLib closes also when its receiver does not start', () async {
    final transport = _Breaking();
    await Tdlib.start(transport: transport, logVerbosityLevel: 0);
    addTearDown(() async => Tdlib.instance?.close());
    final tg = await Telegram.open();
    await tg.call({'@type': 'getAuthorizationState'});
    await transport.breakOff();
    transport.refuses = true;
    await pumpEventQueue();
    final closed = tg.close();
    await pumpEventQueue();
    transport.refuses = false;
    final next = await Telegram.open(patience: const Duration(seconds: 5));
    await closed;
    await next.close();
  }, skip: !(Platform.isLinux || Platform.isMacOS));

  test('native TDLib never gets what was given up while it waited', () async {
    final transport = _Breaking();
    await Tdlib.start(transport: transport, logVerbosityLevel: 0);
    addTearDown(() async => Tdlib.instance?.close());
    final tg = await Telegram.open();
    await tg.call({'@type': 'getAuthorizationState'});
    final gate = transport.gate = Completer<void>();
    await transport.breakOff();
    final given = expectLater(
      tg.call({
        '@type': 'setAuthenticationPhoneNumber',
        'phone_number': '9996612345',
      }),
      throwsA(isA<TdClientClosedException>()),
    );
    await pumpEventQueue();
    final closed = tg.close();
    gate.complete();
    await given;
    await closed;
    expect(transport.sent.join(), contains('"close"'));
    expect(transport.sent.join(), isNot(contains('PhoneNumber')));
    await expectLater(
      tg.call({'@type': 'getAuthorizationState'}),
      throwsA(isA<TdClientClosedException>()),
    );
  }, skip: !(Platform.isLinux || Platform.isMacOS));

  test('native TDLib is not opened twice at once', () async {
    final tg = await Telegram.open();
    addTearDown(() async => Tdlib.instance?.close());
    const patience = Duration(milliseconds: 100);
    await expectLater(
      Telegram.open(patience: patience),
      throwsA(isA<Problem>()),
    );
    await tg.close();
    await (await Telegram.open(patience: patience)).close();
  }, skip: !(Platform.isLinux || Platform.isMacOS));

  test(
    'native TDLib drops the proxy it remembers for a direct connection',
    () async {
      final folder = await Directory.systemTemp.createTemp('gramix-test-');
      final parameters = {
        '@type': 'setTdlibParameters',
        'database_directory': folder.path,
        'database_encryption_key': newKey(),
        'use_file_database': true,
        'api_id': 123456,
        'api_hash': '00000000000000000000000000000000',
        'system_language_code': 'en',
        'device_model': 'Offline test',
        'application_version': '0.1',
      };
      late Telegram tg;
      addTearDown(() async {
        await tg.close();
        await Tdlib.instance?.close();
        await folder.delete(recursive: true);
      });
      // Nothing here may reach the network.
      Future<Json> offline(Json r) async {
        if (r['type']?['@type'] == 'networkTypeOther') return {'@type': 'ok'};
        if (r['@type'] == 'pingProxy') return {'seconds': .01};
        return tg.call(r);
      }

      Future<Iterable<Object?>> enabled() async =>
          ((await tg.call({'@type': 'getProxies'}))['proxies'] as List).map(
            (p) => p['is_enabled'],
          );
      tg = await Telegram.open();
      await startRoute(offline, parseProxy('socks5://127.0.0.1:9'), parameters);
      expect(await enabled(), [true]);
      await tg.close();
      tg = await Telegram.open();
      await startRoute(offline, null, parameters);
      expect(await enabled(), [false]);
    },
    skip: !(Platform.isLinux || Platform.isMacOS),
    timeout: const Timeout(Duration(seconds: 40)),
  );
}

/// Receives like the real one until [breakOff].
class _Breaking extends TdTransport {
  var _real = TdFfiTransport();
  int starts = 0;
  bool deaf = false, refuses = false;
  Completer<void>? gate;
  final sent = <String>[];
  late void Function(List<TdEvent>) _onEvents;
  late void Function(Object) _onError;

  @override
  Future<void> start(
    void Function(List<TdEvent> events) onEvents,
    void Function(Object error) onError,
  ) {
    _onEvents = onEvents;
    _onError = onError;
    return resume();
  }

  @override
  Future<void> resume() async {
    await gate?.future;
    if (refuses) throw StateError('no');
    starts++;
    deaf = false;
    final real = _real = TdFfiTransport()..updateDemand(demand);
    await real.start((events) {
      if (!deaf) _onEvents(events);
    }, _onError);
  }

  Future<void> breakOff() async {
    await _real.close();
    _onError(const TdTransportException('broken'));
  }

  @override
  void updateDemand(TdEventDemand demand) {
    super.updateDemand(demand);
    _real.updateDemand(demand);
  }

  @override
  int createClientId() => _real.createClientId();
  @override
  void send(int clientId, String request) {
    sent.add(request);
    _real.send(clientId, request);
  }

  @override
  String? execute(String request) => _real.execute(request);
  @override
  Future<void> close() => _real.close();
}
