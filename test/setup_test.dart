import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:gramix/ui/core/logo.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/app.dart';
import 'package:gramix/playback/playback.dart';
import 'package:tdlib/td_raw.dart';

final _nowhere = foldersProvider.overrideWithValue(
  () async => (data: '/nowhere', cache: '/nowhere'),
);

void main() {
  testWidgets('no Telegram client at launch or for invalid proxy input', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1440);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({
      'id': '123456',
      'hash': '00000000000000000000000000000000',
    });
    await tester.pumpWidget(
      ProviderScope(overrides: [_nowhere], child: const Gramix()),
    );
    await tester.pumpAndSettle();
    expect(Tdlib.instance, isNull);
    expect(find.byType(GramixName), findsOneWidget);
    expect(find.text('API ID'), findsNothing);
    expect(find.text('API hash'), findsNothing);
    await tester.tap(find.byTooltip('Proxy settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add proxy'));
    await tester.pumpAndSettle();
    final input = find.byType(TextField).last;
    expect(tester.widget<TextField>(input).obscureText, true);
    await tester.enterText(input, 'https://example.com/socks');
    await tester.tap(find.text('Review proxy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use a Telegram proxy link'), findsOneWidget);
    await tester.enterText(input, 'example.org:8080');
    await tester.tap(find.text('Review proxy'));
    await tester.pumpAndSettle();
    expect(find.text('Server'), findsOneWidget);
    expect(find.text('8080'), findsOneWidget);
    expect(find.text('Save and connect'), findsOneWidget);
    expect(Tdlib.instance, isNull);
  });

  testWidgets('preview is available without a session on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [_nowhere, playbackProvider.overrideWithValue(Playback())],
        child: const Gramix(),
      ),
    );
    await tester.pumpAndSettle();
    final preview = find.byTooltip('Try the player offline');
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Surf'), findsOneWidget);
    expect(find.text('Rain'), findsOneWidget);
    expect(Tdlib.instance, isNull);
    await tester.tap(find.byTooltip('Exit preview'));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Continue with phone'), findsOneWidget);
    expect(Tdlib.instance, isNull);
  });
}
