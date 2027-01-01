import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';

void main() {
  test('a proxy link becomes the right request', () {
    final p = parseProxy('socks5://u:p%40ss@127.0.0.1:1080');
    expect(p['type'], {
      '@type': 'proxyTypeSocks5',
      'username': 'u',
      'password': 'p@ss',
    });
    expect(
      parseProxy(
        'https://t.me/socks?server=host&port=9050&user=a&pass=b',
      )['port'],
      9050,
    );
    expect(
      parseProxy(
        'tg://proxy?server=host&port=443&secret=aabbccddaabbccddaabbccddaabbccdd',
      )['type'],
      {
        '@type': 'proxyTypeMtproto',
        'secret': 'aabbccddaabbccddaabbccddaabbccdd',
      },
    );
    for (final s in [
      '',
      'tg://proxy?server=x&port=443',
      'tg://proxy?server=x&port=443&secret=aabb',
      'tg://socks?server=x&port=443&port=80',
      'socks5://example.org:8080/invalid',
      'tg://socks?server=host:8888&port=443',
      'https://invalid/socks?server=x&port=443',
      'socks5://host:0',
      'socks5://host:65536',
      'tg://socks?server=a%20b&port=123',
    ]) {
      expect(() => parseProxy(s), throwsA(isA<Problem>()), reason: s);
    }
  });

  test(
    'the route is queued before parameters and verified before ping',
    () async {
      final submitted = Completer<void>();
      final log = <String>[];
      Future<Json> invoke(Json q) async {
        log.add(q['type']?['@type'] ?? q['@type']);
        if (q['@type'] == 'setTdlibParameters') submitted.complete();
        await submitted.future;
        return switch (q['@type']) {
          'addProxy' => {'is_enabled': true, 'id': 5},
          'getProxies' => {
            'proxies': [
              {'is_enabled': true, 'id': 5},
            ],
          },
          'pingProxy' => {'seconds': .083},
          _ => {'@type': 'ok'},
        };
      }

      expect(
        await startRoute(invoke, parseProxy('socks5://host:9999'), {
          '@type': 'setTdlibParameters',
        }),
        83,
      );
      expect(log, [
        'networkTypeNone',
        'addProxy',
        'setTdlibParameters',
        'getProxies',
        'networkTypeOther',
        'pingProxy',
      ]);
    },
  );
  test('a proxy that is off is not tried again', () async {
    final requests = <Json>[];
    await expectLater(
      startRoute(
        (req) async {
          requests.add(req);
          return {'is_enabled': false};
        },
        parseProxy('socks5://host:123'),
        {'@type': 'setTdlibParameters'},
      ),
      throwsA(isA<Problem>()),
    );
    expect(
      requests.any((q) => q['type']?['@type'] == 'networkTypeOther'),
      false,
    );
    expect(requests.last['type']['@type'], 'networkTypeNone');
  });
  test('every login step sends the right request', () {
    expect(
      loginRequest(
        'authorizationStateWaitPhoneNumber',
        ' +12 ',
      )['phone_number'],
      '+12',
    );
    expect(loginRequest('authorizationStateWaitCode', ' 123 ')['code'], '123');
    expect(
      loginRequest('authorizationStateWaitPassword', ' space ')['password'],
      ' space ',
    );
    expect(
      loginRequest('authorizationStateWaitEmailCode', ' 111 ')['code']['code'],
      '111',
    );
    expect(
      () => loginRequest('authorizationStateWaitRegistration', ''),
      throwsA(isA<Problem>()),
    );
  });
  test('an unknown error does not show what the server wrote', () async {
    await expectLater(
      checked(
        (q) async => {
          '@type': 'error',
          'message': 'private phone 1234',
          'code': 400,
        },
        {'@type': 'getChats'},
      ),
      throwsA(predicate((e) => e is Problem && !e.message.contains('1234'))),
    );
  });
  test('voice notes are left out, the same file counts once', () {
    Json m(String id, int file) => {
      'content': {
        '@type': 'messageAudio',
        'audio': {
          'title': 'Song',
          'audio': {
            'id': file,
            'size': 65536,
            'remote': {'unique_id': id},
          },
        },
      },
    };
    final songs = songsFrom([
      m('x', 7),
      m('x', 8),
      m('y', 9),
      m('', 10),
      m('', 11),
      {
        'content': {'@type': 'messageVoiceNote'},
      },
    ]);
    expect(songs.map((s) => s.fileId), [7, 9, 10, 11]);
  });

  group('without a proxy', () {
    late List<String> log;
    Future<Json> Function(Json) replies({bool on = false, Object? ping}) {
      log = [];
      return (req) async {
        log.add(req['type']?['@type'] as String? ?? req['@type'] as String);
        if (req['@type'] == 'pingProxy') {
          expect(req['proxy'], isNull);
          if (ping != null) throw ping;
          return {'seconds': .05};
        }
        return {
          'proxies': [
            {'id': 3, 'is_enabled': on},
          ],
        };
      };
    }

    test('an old proxy is switched off before going online', () async {
      expect(await startRoute(replies(), null, {'@type': 'params'}), 50);
      expect(log, [
        'networkTypeNone',
        'disableProxy',
        'params',
        'getProxies',
        'networkTypeOther',
        'pingProxy',
      ]);
    });

    test('stays offline while an old proxy is still on', () async {
      await expectLater(
        startRoute(replies(on: true), null, {'@type': 'params'}),
        throwsA(isA<Problem>()),
      );
      expect(log, isNot(contains('networkTypeOther')));
    });

    testWidgets('Telegram has 16 seconds to answer', (tester) async {
      final answer = replies();
      Object? problem;
      startRoute(
        (r) => r['@type'] == 'pingProxy' ? Completer<Json>().future : answer(r),
        null,
        {'@type': 'params'},
      ).then<void>((_) {}, onError: (Object e) => problem = e).ignore();
      await tester.pump(const Duration(seconds: 15));
      expect((problem, log.last), (null, 'networkTypeOther'));
      await tester.pump(const Duration(seconds: 1));
      expect(problem, isA<Unreachable>());
      expect(log.last, 'networkTypeNone');
    });

    testWidgets('a ping gives up before its connection is closed', (
      tester,
    ) async {
      Object? problem;
      checked((_) => Completer<Json>().future, {
        '@type': 'pingProxy',
      }).then<void>((_) {}, onError: (Object e) => problem = e).ignore();
      await tester.pump(const Duration(milliseconds: 15800));
      expect(problem, isNull);
      await tester.pump(const Duration(milliseconds: 150));
      expect(problem, isA<TimeoutException>());
    });

    test('an unreachable Telegram suggests a proxy', () async {
      for (final error in [
        TimeoutException('slow'),
        const Problem('Proxy unavailable.'),
      ]) {
        await expectLater(
          startRoute(replies(ping: error), null, {'@type': 'params'}),
          throwsA(
            isA<Unreachable>().having(
              (e) => e.message,
              'text',
              contains('add a proxy'),
            ),
          ),
        );
        expect(log.last, 'networkTypeNone');
      }
    });
  });

  test('both kinds of wait orders carry their length', () async {
    for (final (code, text) in [
      (420, 'FLOOD_WAIT_17'),
      (429, 'Too Many Requests: retry after 17'),
    ]) {
      await expectLater(
        checked(
          (_) async => {'@type': 'error', 'code': code, 'message': text},
          {'@type': 'searchMessages'},
        ),
        throwsA(
          isA<FloodWait>().having((e) => e.wait.inSeconds, 'seconds', 17),
        ),
      );
    }
  });

  test('too many tries are not told to try again', () async {
    for (final text in [
      'PHONE_NUMBER_FLOOD',
      'PHONE_PASSWORD_FLOOD',
      'Too Many Requests: retry after 7200',
    ]) {
      await expectLater(
        checked((_) async => {'@type': 'error', 'code': 420, 'message': text}, {
          '@type': 'setAuthenticationPhoneNumber',
        }),
        throwsA(
          isA<Problem>().having((e) => e.message, 'text', contains('wait')),
        ),
      );
    }
  });

  test('a page of audio keeps copies and passes the offset on', () async {
    late Json asked;
    Json message(int id) => {
      '@type': 'message',
      'id': id,
      'chat_id': 5,
      'date': 100 + id,
      'content': {
        '@type': 'messageAudio',
        'audio': {
          'title': 'Same',
          'duration': 1,
          'audio': {
            'id': id,
            'size': 9,
            'remote': {'id': 'r', 'unique_id': 'same'},
          },
        },
      },
    };
    final page = await audioPage(
      (request) async {
        asked = request;
        return {
          'messages': [message(1), message(2)],
          'next_offset': 'more',
        };
      },
      offset: 'from',
      minDate: 77,
    );
    expect(page.songs.map((s) => s.date), [101, 102]);
    expect(page.next, 'more');
    expect(asked['chat_list'], isNull);
    expect((asked['offset'], asked['min_date']), ('from', 77));
    expect(asked['filter'], {'@type': 'searchMessagesFilterAudio'});
  });

  test('a check for official apps is declined at once', () async {
    for (final type in [
      'updateApplicationVerificationRequired',
      'updateApplicationRecaptchaVerificationRequired',
    ]) {
      expect(Telegram.wanted, contains(type));
      expect(declineCheck({'@type': type, 'verification_id': 7}), {
        '@type': 'setApplicationVerificationToken',
        'verification_id': 7,
        'token': '',
      });
    }
    expect(declineCheck({'@type': 'updateFile'}), isNull);
    await expectLater(
      checked(
        (_) async => {
          '@type': 'error',
          'code': 400,
          'message': 'VERIFICATION_FAILED',
        },
        {'@type': 'setAuthenticationPhoneNumber'},
      ),
      throwsA(
        isA<Problem>().having((e) => e.message, 'text', contains('QR code')),
      ),
    );
  });

  test('a known account goes online without waiting for an answer', () async {
    final log = <String>[];
    final ping = await startRoute(
      (r) async {
        log.add(r['@type'] as String);
        return r['@type'] == 'getProxies' ? {'proxies': <Json>[]} : {};
      },
      null,
      {'@type': 'params'},
      wait: false,
    );
    expect(ping, isNull);
    expect(log, isNot(contains('pingProxy')));
    expect(log.last, 'setNetworkType');
  });
}
