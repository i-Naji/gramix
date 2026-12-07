import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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

  test(
    'native TDLib is not opened twice at once',
    () async {
      final tg = await Telegram.open();
      addTearDown(() async => Tdlib.instance?.close());
      const patience = Duration(milliseconds: 100);
      await expectLater(
        Telegram.open(patience: patience),
        throwsA(isA<Problem>()),
      );
      await tg.close();
      await (await Telegram.open(patience: patience)).close();
    },
    skip: !(Platform.isLinux || Platform.isMacOS),
  );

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
