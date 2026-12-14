import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/login/login_parts.dart';
import 'package:gramix/ui/app.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'fake_client.dart';
import 'fake_player.dart';

void main() {
  setUpAll(() async {
    // The letters of the test font are twice as wide as real ones.
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final file = File('$fonts/Roboto-$weight.ttf');
      roboto.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await roboto.load();
  });

  test('a saved proxy reads back the same, a login link is no proxy', () {
    for (final raw in [
      'example.org:1080',
      'example.org:1080:u:p',
      'socks5://u:p%40ss@host:8080',
      '[::1]:9050',
      'http://user:pass@example.org:80/',
      'tg://proxy?server=host&port=1234&secret=AAAAAAAAAAAAAAAAAAAAAA',
      't.me/socks?server=host&port=99',
      'tg://proxy?server=host&port=1234&secret=AAAAAAAAAAAAAAAAAAAAAA==',
    ]) {
      final parsed = ProxySettings.parse(raw);
      expect(ProxySettings.parse(parsed.link).parameters, parsed.parameters);
    }
    for (final wrong in [
      'tg://login?token=wrong',
      'http://example.org',
      'https://example.org:443',
      'socks5://bad%20host:8000',
      'tg://proxy?server=x&port=80&secret=bad',
    ]) {
      expect(() => ProxySettings.parse(wrong), throwsA(isA<Problem>()));
    }
  });

  Future<void> open(WidgetTester tester, FakeClient client) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackProvider.overrideWithValue(
            Playback(createPlayer: ControlledPlayer.new),
          ),
          credentialsProvider.overrideWithValue((id: '1234', hash: 'ab' * 16)),
          foldersProvider.overrideWithValue(
            () async => (data: '/nowhere', cache: '/nowhere'),
          ),
          libraryOpenerProvider.overrideWithValue(
            (_) => Library(LibraryDb(NativeDatabase.memory())),
          ),
          telegramOpenerProvider.overrideWithValue(() async => client),
        ],
        child: const Gramix(),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  final number = find.byKey(const Key('number')),
      code = find.byKey(const Key('code'));

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  String typed(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  SessionController session(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  ).read(sessionProvider.notifier);

  testWidgets('phone and QR sign in work without a proxy', (tester) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Try the player offline'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tap(tester, find.text('Continue with phone'));
    await tester.enterText(number, '+12025550123');
    await tester.pump();
    expect(typed(tester, code), '1');
    expect(find.text('Send to +1 202 555 0123'), findsOneWidget);
    await tap(tester, find.text('Send code'));
    expect(client.log, ['connect', 'setAuthenticationPhoneNumber']);
    expect(client.requests.last['phone_number'], '+12025550123');
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.text('Log in with QR code'));
    expect(client.log.last, 'requestQrCodeAuthentication');
  });

  testWidgets('the code and the country follow each other', (tester) async {
    await open(tester, FakeClient());
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await tester.enterText(code, '۹۸');
    await tester.enterText(number, '09123456789');
    await tester.pump();
    expect(find.text('Iran'), findsOneWidget);
    expect(typed(tester, number), '0912 345 6789');
    expect(find.text('Send to +98 912 345 6789'), findsOneWidget);
    await tester.enterText(code, '999');
    await tester.pump();
    expect(find.text('Choose country'), findsOneWidget);
    await tap(tester, find.text('Choose country'));
    await tester.enterText(find.byType(TextField).last, 'آلمان');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Germany'));
    expect(typed(tester, code), '49');
    expect(typed(tester, number), '0912 345 6789');
  });

  testWidgets('a country is found by name, code and letter', (tester) async {
    await open(tester, FakeClient());
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await tester.enterText(code, '98');
    await tester.pump();
    await tap(tester, find.text('Iran'));
    expect(find.text('Selected'), findsOneWidget);
    expect(find.text('Afghanistan'), findsOneWidget);
    expect(find.text('Åland Islands'), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('letters'))) + const Offset(0, 60),
    );
    await tester.pumpAndSettle();
    expect(find.text('Afghanistan'), findsNothing);
    final search = find.byType(TextField).last;
    await tester.enterText(search, 'king');
    await tester.pumpAndSettle();
    expect(find.text('United Kingdom'), findsOneWidget);
    await tester.enterText(search, '+44');
    await tester.pumpAndSettle();
    expect(find.text('United Kingdom'), findsOneWidget);
    await tester.enterText(search, 'xx');
    await tester.pumpAndSettle();
    expect(find.text('No country found'), findsOneWidget);
  });

  testWidgets('a QR code from an earlier start does not get in the way', (
    tester,
  ) async {
    final client = FakeClient()
      ..authorization = {
        '@type': 'authorizationStateWaitOtherDeviceConfirmation',
        'link': 'tg://login?token=x',
      };
    await open(tester, client);
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    await tap(tester, find.text('Log in with QR code'));
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.ensureVisible(find.text('Log in by phone'));
    await tester.tap(find.text('Log in by phone'));
    // It touches files, so it needs real time.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Send code'), findsOneWidget);
    expect(client.log, contains('logout'));
  });

  testWidgets('a proxy is offered when Telegram can\'t be reached', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final client = FakeClient()..connecting = Completer();
    await open(tester, client);
    expect(find.text('Continue with phone'), findsOneWidget);
    await tap(tester, find.text('Continue with phone'));
    await tester.enterText(code, '98');
    await tester.enterText(number, '09123456789');
    client.connecting!.completeError(const Unreachable());
    await tester.pumpAndSettle();
    expect(find.text('Telegram can\'t be reached'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Use a proxy'));
    expect(find.text('Paste proxy link'), findsOneWidget);
    await tap(tester, find.byTooltip('Close'));
    expect(typed(tester, number), '0912 345 6789');
    client.connecting = null;
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.text('Try again'));
    expect(find.text('Telegram can\'t be reached'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a proxy link can be pasted while logging in', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 't.me/socks?server=example.org&port=1080'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Proxy settings'));
    await tap(tester, find.text('Paste proxy link'));
    await tap(tester, find.text('Save and connect'));
    expect(client.proxy!['server'], 'example.org');
    expect(find.text('Connected to example.org'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    expect(find.text('SOCKS5, port 1080'), findsOneWidget);
  });

  testWidgets('logging in without the proxy that was removed asks first', (
    tester,
  ) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    final proxy = ProxySettings.parse('example.org:9050');
    await session(tester).useProxy(proxy);
    await session(tester).removeProxy(proxy);
    await tester.pumpAndSettle();
    client.log.clear();
    await tap(tester, find.text('Log in with QR code'));
    expect(find.text('Connect without a proxy?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(client.log, isEmpty);
    await tap(tester, find.text('Log in with QR code'));
    await tap(tester, find.text('Connect directly'));
    expect(client.log, ['connect', 'requestQrCodeAuthentication']);
  });

  testWidgets('a proxy that fails says so, also after the direct way did', (
    tester,
  ) async {
    final client = FakeClient()..failure = const Unreachable();
    await open(tester, client);
    await tester.pumpAndSettle();
    client.failure = const Problem('The proxy does not answer.');
    await session(tester).useProxy(ProxySettings.parse('example.org:9050'));
    await tester.pumpAndSettle();
    expect(find.text('The proxy does not answer.'), findsOneWidget);
  });

  testWidgets('a code that comes late still opens the code page', (
    tester,
  ) async {
    final client = FakeClient()
      ..authorization = {
        '@type': 'authorizationStateWaitCode',
        'code_info': {'phone_number': '12025550123'},
      };
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Edit'));
    expect(find.text('Login code'), findsNothing);
    expect(typed(tester, code), '1');
    expect(typed(tester, number), '202 555 0123');
    client.authorization = {
      '@type': 'authorizationStateWaitCode',
      'code_info': {'phone_number': '12025550199'},
    };
    client.changed!();
    await tester.pumpAndSettle();
    expect(find.text('Login code'), findsOneWidget);
    expect(find.text('+1 202 555 0199'), findsOneWidget);
  });

  testWidgets('a changed proxy replaces the old one only when it works', (
    tester,
  ) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await session(tester).useProxy(ProxySettings.parse('old.example.org:1080'));
    await session(tester).useProxy(ProxySettings.parse('two.example.org:1080'));
    client.pinged.clear();
    Future<void> change(String host) async {
      await tap(tester, find.byTooltip('More for two.example.org:1080'));
      await tap(tester, find.text('Edit'));
      await tester.enterText(find.byType(TextField).first, host);
      await tap(tester, find.text('Save and connect'));
    }

    await tap(tester, find.byTooltip('Proxy settings'));
    expect(client.pinged, isEmpty);
    expect(find.text('42 ms'), findsOneWidget);
    client.silent = true;
    await change('new.example.org');
    expect(find.text('two.example.org'), findsOneWidget);
    await tap(tester, find.text('Test connection'));
    expect(find.text('42 ms'), findsNothing);
    expect(find.text('No answer'), findsWidgets);
    client.silent = false;
    await change('good.example.org');
    expect(find.text('good.example.org'), findsOneWidget);
    expect(find.text('two.example.org'), findsNothing);
  });

  testWidgets('the proxies can be closed while one connects', (tester) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await session(tester).useProxy(ProxySettings.parse('old.example.org:1080'));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Proxy settings'));
    await tap(tester, find.byTooltip('More for old.example.org:1080'));
    await tap(tester, find.text('Edit'));
    await tester.enterText(find.byType(TextField).first, 'new.example.org');
    client.connecting = Completer();
    await tester.tap(find.text('Save and connect'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    client.connecting!.complete(42);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final proxies = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).read(sessionProvider).proxies;
    expect(proxies.single.host, 'new.example.org');
  });

  testWidgets('a code that waits is still there after going back', (
    tester,
  ) async {
    final client = FakeClient()
      ..authorization = {
        '@type': 'authorizationStateWaitCode',
        'code_info': {'phone_number': '+989123456789'},
      };
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Edit'));
    expect(typed(tester, number), '912 345 6789');
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('Login code'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.text('Continue with phone'));
    expect(find.text('Login code'), findsOneWidget);
  });

  testWidgets('the old code is gone once another number was sent', (
    tester,
  ) async {
    final client = FakeClient()
      ..authorization = {
        '@type': 'authorizationStateWaitCode',
        'code_info': {'phone_number': '989123456789'},
      }
      ..answer = const Problem('Check the number.');
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Edit'));
    await tap(tester, find.text('Send code'));
    expect(find.text('Check the number.'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('Continue with phone'), findsOneWidget);
    await tap(tester, find.text('Continue with phone'));
    expect(find.text('Send code'), findsOneWidget);
  });

  testWidgets('the wait for a new code goes on while the number is edited', (
    tester,
  ) async {
    final client = FakeClient()
      ..authorization = {
        '@type': 'authorizationStateWaitCode',
        'code_info': {
          'phone_number': '989123456789',
          'timeout': 60,
          'next_type': {'@type': 'authenticationCodeTypeSms'},
        },
      };
    await open(tester, client);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Resend code in 1:00'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.textContaining('Resend code'), findsNothing);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Resend code in 1:00'), findsNothing);
    expect(find.textContaining('Resend code in 0:5'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a connection that hangs holds nothing up', (tester) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await session(tester).disconnect();
    client.hanging = Completer();
    await tester.enterText(code, '98');
    await tester.enterText(number, '9123456789');
    await tester.pump();
    Future<void> wait() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.tap(find.text('Send code'));
    await wait();
    await tester.tap(find.byTooltip('Proxy settings'));
    await wait();
    expect(find.text('Stop connecting'), findsOneWidget);
    for (final row in ['Add proxy', 'Paste proxy link']) {
      expect(
        tester.widget<GroupRow>(find.widgetWithText(GroupRow, row)).onTap,
        isNotNull,
      );
    }
    await tester.tap(find.byTooltip('Close'));
    await wait();
    await tester.tap(find.text('Cancel'));
    await wait();
    expect(find.text('Send code'), findsOneWidget);
    expect(find.byType(LoginError), findsNothing);
    client.hanging = Completer();
    await tester.tap(find.text('Send code'));
    await wait();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.enterText(number, '9120000000');
    await wait();
    expect(typed(tester, number), '912 000 0000');
    expect(find.text('Cancel'), findsNothing);
    client.hanging = null;
    await tester.tap(find.text('Send code'));
    await wait();
    expect(
      client.asked('setAuthenticationPhoneNumber').single['phone_number'],
      '+989120000000',
    );
  });

  testWidgets('typing does not end a proxy that connects', (tester) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await session(tester).disconnect();
    client.hanging = Completer();
    final used = session(
      tester,
    ).useProxy(ProxySettings.parse('socks5://127.0.0.1:1080'));
    Future<void> wait() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await wait();
    await tester.enterText(number, '9120000000');
    await wait();
    expect(find.text('Cancel'), findsOneWidget);
    client.hanging!.complete(5);
    await tester.runAsync(() async => expect(await used, isTrue));
    await tester.pumpAndSettle();
  });

  testWidgets('a sign out that still runs shows no step of its own', (
    tester,
  ) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    client.step('authorizationStateLoggingOut');
    await tester.pumpAndSettle();
    expect(find.text('Sign-in unavailable'), findsNothing);
    expect(find.text('Continue with phone'), findsOneWidget);
  });

  testWidgets('the first connection leaves the keyboard open', (tester) async {
    final client = FakeClient()..connecting = Completer();
    await open(tester, client);
    await tester.tap(find.text('Continue with phone'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(number);
    client.connecting!.complete(42);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(number);
    expect(field.focusNode!.hasPrimaryFocus, isTrue);
  });

  testWidgets('the code page opens at the top, ready to type', (tester) async {
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await tester.tap(number);
    client.authorization = {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
      },
    };
    client.changed!();
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    expect(
      tester.getTopLeft(find.byType(LoginStep)).dy,
      lessThan(tester.getBottomLeft(find.byTooltip('Back')).dy + 14),
    );
  });

  final sent = <Json>[];

  setUp(sent.clear);
}
