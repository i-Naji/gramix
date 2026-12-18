import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/features/shell/shell.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/login/challenge.dart';
import 'package:gramix/ui/features/login/login_art.dart';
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

  testWidgets('the button stays above the keyboard on a short phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(750, 1334);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 40);
    tester.view.viewInsets = const FakeViewPadding(bottom: 520);
    addTearDown(tester.view.reset);
    await open(tester, FakeClient());
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    expect(
      tester.getBottomLeft(find.byType(LoginButton)).dy,
      lessThanOrEqualTo(667 - 260),
    );
  });

  testWidgets('the picture stays where it is when a keyboard opens', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    Future<List<Rect>> places(String title) async {
      final found = <Rect>[];
      for (final keyboard in [0.0, 120.0, 291.0, 380.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pump();
        found
          ..add(tester.getRect(find.byType(StepArt)))
          ..add(tester.getRect(find.text(title)));
      }
      expect(found.toSet(), hasLength(2), reason: '$title $found');
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      return found.take(2).toList();
    }

    for (final size in const [Size(402, 874), Size(375, 667)]) {
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(top: 40, bottom: 34);
      client.step('authorizationStateWaitPhoneNumber');
      await tester.pumpAndSettle();
      final phone = await places('Your phone number');
      client.authorization = {
        '@type': 'authorizationStateWaitCode',
        'code_info': {
          'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
        },
      };
      client.changed!();
      await tester.pumpAndSettle();
      final code = await places('Check your messages');
      client.step('authorizationStateWaitPassword');
      await tester.pumpAndSettle();
      final password = await places('Two-step verification');
      expect(code.first, phone.first);
      expect(password.first, phone.first);
      expect(code.last.top, phone.last.top);
      expect(password.last.top, phone.last.top);
    }
  });

  testWidgets('the button stays above the keyboard below a warning', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 62)
      ..viewInsets = const FakeViewPadding(bottom: 291);
    addTearDown(tester.view.reset);
    await open(tester, FakeClient()..failure = const Unreachable());
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    expect(find.text('Use a proxy'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(LoginButton)).dy,
      lessThanOrEqualTo(874 - 291),
    );
  });

  for (final (size, text) in const [
    (Size(320, 600), 1.0),
    (Size(360, 700), 1.25),
    (Size(360, 780), 1.3),
  ]) {
    testWidgets('a new password fits $size with a keyboard and text of $text', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 24);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final client = FakeClient()
        ..authorization = {
          '@type': 'authorizationStateWaitPassword',
          'has_recovery_email_address': true,
        };
      await open(tester, client);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Send a recovery code'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.showKeyboard(find.byType(TextField).last);
      await tester.pumpAndSettle();
      expect(find.byType(TextField).last.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('the longest country code is not cut', (tester) async {
    for (final scale in [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(const SizedBox());
      await open(tester, FakeClient());
      await tester.pumpAndSettle();
      await tap(tester, find.text('Continue with phone'));
      for (final digits in ['98', '971', '1684']) {
        await tester.enterText(code, digits);
        await tester.pumpAndSettle();
        final text = tester.state<ScrollableState>(
          find.descendant(of: code, matching: find.byType(Scrollable)),
        );
        expect(text.position.maxScrollExtent, 0, reason: '+$digits at $scale');
      }
    }
  });

  testWidgets('countries can be searched on a phone on its side', (
    tester,
  ) async {
    await open(tester, FakeClient());
    await tester.pumpAndSettle();
    await tap(tester, find.text('Continue with phone'));
    await tester.enterText(code, '98');
    await tester.pump();
    await tap(tester, find.text('Iran'));
    addTearDown(tester.view.reset);
    for (final (size, keyboard) in const [
      (Size(720, 360), 220.0),
      (Size(360, 480), 350.0),
    ]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 24)
        ..viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'king');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.text('United Kingdom').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('every page fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final client = FakeClient();
    await open(tester, client);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Continue with phone'));
    expect(tester.takeException(), isNull);
    client.authorization = {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        'phone_number': '989123456789',
        'type': {'@type': 'authenticationCodeTypeTelegramMessage', 'length': 6},
        'timeout': 90,
        'next_type': {'@type': 'authenticationCodeTypeSms'},
      },
    };
    client.changed!();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Check Telegram'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.step('authorizationStateWaitPassword');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved session opens straight from the check', (tester) async {
    final client = FakeClient()
      ..authorization = {'@type': 'authorizationStateReady'};
    await open(tester, client);
    await tester.pumpAndSettle();
    expect(find.byType(Shell), findsOneWidget);
    // The database ends its streams with timers.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    // The database ends its streams with timers.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  final sent = <Json>[];

  bool answers = true;
  Widget screen(Json data, {bool busy = false}) => MaterialApp(
    home: Scaffold(
      body: Challenge(
        key: ValueKey(data['@type']),
        data: data,
        issue: null,
        busy: busy,
        onPhone: () {},
        onQr: () {},
        send: (request) async {
          sent.add(request);
          return answers;
        },
      ),
    ),
  );
  setUp(sent.clear);
  testWidgets('a new QR code replaces the old one, its link is not shown', (
    tester,
  ) async {
    for (final token in ['first', 'second']) {
      final link = 'tg://login?token=$token';
      await tester.pumpWidget(
        screen({
          '@type': 'authorizationStateWaitOtherDeviceConfirmation',
          'link': link,
        }),
      );
      await tester.pump();
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(QrImageView),
          matching: find.byType(CustomPaint),
        ),
      );
      final actual = paint.painter! as QrPainter;
      final expected = QrPainter(
        data: link,
        version: QrVersions.auto,
        gapless: actual.gapless,
      );
      await tester.runAsync(() async {
        final pixels = await actual.toImageData(210);
        final reference = await expected.toImageData(210);
        expect(pixels!.buffer.asUint8List(), reference!.buffer.asUint8List());
      });
      expect(find.text(link), findsNothing);
    }
  });
  testWidgets('a new code can be asked for after the wait, in any digits', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitCode',
        'code_info': {
          'type': {'@type': 'authenticationCodeTypeTelegramMessage'},
          'timeout': 2,
          'next_type': {'@type': 'authenticationCodeTypeSms'},
        },
      }),
    );
    expect(find.text('Resend code in 0:02'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Resend code'));
    expect(sent.single['@type'], 'resendAuthenticationCode');
    await tester.enterText(find.byType(TextField), '۱۲۳۴۵');
    await tester.tap(find.text('Continue'));
    expect(sent.last, {'@type': 'checkAuthenticationCode', 'code': '12345'});
  });
  testWidgets('a resend that fails leaves the code', (tester) async {
    answers = false;
    addTearDown(() => answers = true);
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitCode',
        'code_info': {
          'type': {'@type': 'authenticationCodeTypeSms'},
          'next_type': {'@type': 'authenticationCodeTypeCall'},
        },
      }),
    );
    await tester.enterText(find.byType(TextField), '123');
    await tester.tap(find.text('Resend code'));
    await tester.pump();
    expect(find.text('123'), findsOneWidget);
  });

  testWidgets(
    'a full code is sent by itself, and a wrong one can be replaced',
    (tester) async {
      answers = false;
      addTearDown(() => answers = true);
      await tester.pumpWidget(
        screen({
          '@type': 'authorizationStateWaitCode',
          'code_info': {
            'phone_number': '989123456789',
            'type': {
              '@type': 'authenticationCodeTypeTelegramMessage',
              'length': 5,
            },
          },
        }),
      );
      expect(find.text('Check Telegram'), findsOneWidget);
      expect(find.text('+98 912 345 6789'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '۱۲۳۴');
      await tester.pump();
      expect(sent, isEmpty);
      await tester.enterText(find.byType(TextField), 'Login code: 12345.');
      await tester.pump();
      expect(sent.single, {
        '@type': 'checkAuthenticationCode',
        'code': '12345',
      });
      final field = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      expect(
        field.selection,
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );
      await tester.tap(find.text('Try again'));
      expect(sent.length, 2);
    },
  );

  testWidgets('a code pasted after a few digits is taken whole', (
    tester,
  ) async {
    final step = {
      '@type': 'authorizationStateWaitCode',
      'code_info': {
        'type': {'@type': 'authenticationCodeTypeSms', 'length': 5},
      },
    };
    await tester.pumpWidget(screen(step));
    final field = find.byType(TextField);
    await tester.enterText(field, '12');
    await tester.enterText(field, '1254321');
    expect(sent.single['code'], '54321');
    await tester.pumpWidget(screen(step, busy: true));
    await tester.enterText(field, '99999');
    expect(tester.widget<TextField>(field).controller!.text, '54321');
    expect(sent.length, 1);
  });

  testWidgets('a password does not show up in the field for the mail code', (
    tester,
  ) async {
    Json step(String mail) => {
      '@type': 'authorizationStateWaitPassword',
      'has_recovery_email_address': true,
      'recovery_email_address_pattern': mail,
    };
    await tester.pumpWidget(screen(step('')));
    await tester.enterText(find.byType(TextField), 'my secret');
    await tester.pumpWidget(screen(step('t***@example.org')));
    expect(find.text('Recovery code'), findsOneWidget);
    expect(find.text('my secret'), findsNothing);
  });

  testWidgets('a login email that is out of reach can be reset', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitEmailCode',
        'code_info': {'email_address_pattern': 't***@example.org'},
        'email_address_reset_state': {
          '@type': 'emailAddressResetStateAvailable',
          'wait_period': 0,
        },
      }),
    );
    await tester.tap(find.text('I can\'t open this email'));
    expect(sent.single['@type'], 'resetAuthenticationEmailAddress');
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitEmailCode',
        'code_info': {'email_address_pattern': 't***@example.org'},
        'email_address_reset_state': {
          '@type': 'emailAddressResetStatePending',
          'reset_in': 7200,
        },
      }),
    );
    expect(find.textContaining('in 2 hours'), findsOneWidget);
    await tester.pump(const Duration(hours: 2));
    expect(find.textContaining('in 2 hours'), findsNothing);
    expect(find.text('I can\'t open this email'), findsOneWidget);
  });

  testWidgets('a recovery code that was sent can still be used later', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitPassword',
        'has_recovery_email_address': true,
      }),
    );
    expect(find.text('Recovery code'), findsNothing);
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitPassword',
        'has_recovery_email_address': true,
        'recovery_email_address_pattern': 't***@example.org',
      }),
    );
    expect(find.text('Recovery code'), findsOneWidget);
    expect(find.textContaining('t***@example.org'), findsOneWidget);
  });

  testWidgets('the recovery code can be entered when it was sent', (
    tester,
  ) async {
    final answer = Completer<bool>();
    Widget page([String? mail]) => MaterialApp(
      home: Scaffold(
        body: Challenge(
          data: {
            '@type': 'authorizationStateWaitPassword',
            'has_recovery_email_address': true,
            'recovery_email_address_pattern': ?mail,
          },
          issue: null,
          busy: false,
          onPhone: () {},
          onQr: () {},
          send: (_) => answer.future,
        ),
      ),
    );
    await tester.pumpWidget(page());
    await tester.tap(find.text('Send a recovery code'));
    await tester.pumpWidget(page('t***@example.org'));
    answer.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Recovery code'), findsOneWidget);
    expect(find.text('Use password instead'), findsOneWidget);
  });

  testWidgets('logging in with an email address', (tester) async {
    await tester.pumpWidget(
      screen({'@type': 'authorizationStateWaitEmailAddress'}),
    );
    await tester.enterText(find.byType(TextField), 'test@example.org');
    await tester.tap(find.text('Continue'));
    expect(sent.single, {
      '@type': 'setAuthenticationEmailAddress',
      'email_address': 'test@example.org',
    });
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitEmailCode',
        'code_info': {'email_address_pattern': 't***@example.org'},
      }),
    );
    expect(find.textContaining('t***@example.org'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tap(find.text('Resend code'));
    expect(sent.last['@type'], 'resendAuthenticationCode');
    await tester.enterText(find.byType(TextField), '١٢٣٤٥');
    await tester.tap(find.text('Continue'));
    expect(sent.last, {
      '@type': 'checkAuthenticationEmailCode',
      'code': {'@type': 'emailAddressAuthenticationCode', 'code': '12345'},
    });
  });

  testWidgets('a new password has to be typed twice', (tester) async {
    await tester.pumpWidget(
      screen({
        '@type': 'authorizationStateWaitPassword',
        'has_recovery_email_address': true,
        'password_hint': 'pet',
      }),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.tap(find.text('Send a recovery code'));
    await tester.pumpAndSettle();
    expect(sent.single['@type'], 'requestAuthenticationPasswordRecovery');
    bool focused(int field) => tester
        .state<EditableTextState>(find.byType(EditableText).at(field))
        .widget
        .focusNode
        .hasFocus;
    await tester.enterText(find.byType(TextField).first, '12345');
    for (final field in [1, 2]) {
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(focused(field), isTrue);
    }
    await tester.tap(find.text('Change password and sign in'));
    await tester.pump();
    expect(sent.length, 1);
    expect(find.textContaining('same new password'), findsOneWidget);
  });

  testWidgets('nothing of the login page shows before we know the account', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final folders = Completer<({String data, String cache})>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foldersProvider.overrideWithValue(() => folders.future),
          playbackProvider.overrideWithValue(
            Playback(createPlayer: ControlledPlayer.new),
          ),
        ],
        child: const Gramix(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Continue with phone'), findsNothing);
    folders.complete((data: '/nowhere', cache: '/nowhere'));
    await tester.pumpAndSettle();
    expect(find.text('Continue with phone'), findsOneWidget);
  });
}
