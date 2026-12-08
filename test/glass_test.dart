import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/theme.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    bool glass = true,
    bool contrast = false,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [glassProvider.overrideWithValue(glass)],
      child: MaterialApp(
        theme: gramixTheme(),
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: contrast),
          child: page!,
        ),
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );

  testWidgets('glass is plain when it is off or needs more contrast', (
    tester,
  ) async {
    const pane = Glass(radius: BorderRadius.zero, child: Text('Song'));
    await show(tester, pane);
    bool blurs() =>
        tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled;
    expect(blurs(), isTrue);
    await show(tester, pane, glass: false);
    expect(blurs(), isFalse);
    await show(tester, pane, contrast: true);
    expect(blurs(), isFalse);
  });

  testWidgets(
    'android gets the blur alone, the colours cost too much there',
    (tester) async {
      await show(
        tester,
        const Column(
          children: [
            Glass(radius: BorderRadius.zero, child: Text('Song')),
            Frost(child: Text('Top')),
            PictureGlass(child: Text('Back')),
            SizedBox(height: 40, child: GlassFill()),
          ],
        ),
      );
      final blur = ImageFilter.blur(sigmaX: 20, sigmaY: 20);
      final alone = [
        for (final pane in tester.widgetList<BackdropFilter>(
          find.byType(BackdropFilter),
        ))
          pane.filter == blur,
      ];
      final android = defaultTargetPlatform == TargetPlatform.android;
      expect(alone, List.filled(4, android));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('light glass lets the list through, and its text stays clear', (
    tester,
  ) async {
    late Look look;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [glassProvider.overrideWithValue(true)],
        child: MaterialApp(
          theme: gramixTheme(Brightness.light),
          home: Glass(
            radius: BorderRadius.zero,
            child: Builder(
              builder: (context) {
                look = context.look;
                return const Text('Song');
              },
            ),
          ),
        ),
      ),
    );
    final pane = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => (box.decoration as BoxDecoration).gradient)
        .nonNulls
        .single;
    for (final glass in pane.colors) {
      expect(glass.a, lessThan(.8));
      final behind = Color.alphaBlend(glass, Colors.black).computeLuminance();
      for (final ink in [look.text, look.muted, look.accent]) {
        expect(
          (behind + .05) / (ink.computeLuminance() + .05),
          greaterThan(4.5),
          reason: '$ink on $glass',
        );
      }
    }
  });

  testWidgets('what you typed stays when the glass goes', (tester) async {
    const pane = Glass(radius: BorderRadius.zero, child: TextField());
    await show(tester, pane);
    await tester.enterText(find.byType(TextField), 'server');
    await show(tester, pane, contrast: true);
    expect(find.text('server'), findsOneWidget);
  });

  testWidgets('what is on glass goes on after a change of colours', (
    tester,
  ) async {
    Future<void> paint(Brightness brightness) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: gramixTheme(brightness),
            home: const Glass(radius: BorderRadius.zero, child: TextField()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await paint(Brightness.dark);
    await tester.enterText(find.byType(TextField), 'server');
    await paint(Brightness.light);
    expect(find.text('server'), findsOneWidget);
  });

  testWidgets('a screen reader can close a sheet', (tester) async {
    final reader = tester.ensureSemantics();
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSheet<void>(
            context,
            builder: (_) => const SizedBox(height: 200, child: Text('Sort')),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final handle = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Dismiss',
    );
    tester.semantics.tap(find.semantics.byLabel('Dismiss').last);
    expect(handle, findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('Sort'), findsNothing);
    reader.dispose();
  });

  testWidgets('what went wrong looks different from what worked', (
    tester,
  ) async {
    var undone = 0;
    await show(
      tester,
      Builder(
        builder: (context) => Column(
          children: [
            TextButton(
              onPressed: () => say(context, 'No connection.', wrong: true),
              child: const Text('Fail'),
            ),
            TextButton(
              onPressed: () => say(
                context,
                'Removed',
                action: (label: 'Undo', onTap: () => undone++),
              ),
              child: const Text('Work'),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Fail'));
    await tester.pumpAndSettle();
    expect(find.text('No connection.'), findsOneWidget);
    final sign = tester.widget<Icon>(find.byIcon(Icons.error_outline_rounded));
    expect(sign.color, Look.dark.danger);
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    expect(find.text('No connection.'), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Removed'), findsNothing);
  });

  testWidgets('a message can be seen over an open sheet, and undone once', (
    tester,
  ) async {
    var undone = 0;
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSheet<void>(
            context,
            builder: (context) => SizedBox(
              height: 400,
              child: TextButton(
                onPressed: () => say(
                  context,
                  'Not opened',
                  action: (label: 'Again', onTap: () => undone++),
                ),
                child: const Text('Link'),
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Not opened').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Again'));
    await tester.tap(find.text('Again'));
    expect(undone, 1);
    await tester.tap(find.text('Link'));
    await tester.pump();
    await tester.tap(find.text('Link'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Not opened'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Not opened'), findsNothing);
  });

  testWidgets('a chip gives way under the finger, without a grey patch', (
    tester,
  ) async {
    var taps = 0;
    await show(tester, Pill('Liked', onTap: () => taps++));
    double size() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    expect(size(), 1);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Liked')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(size(), lessThan(1));
    final ink = tester.widget<InkWell>(
      find.descendant(of: find.byType(Press), matching: find.byType(InkWell)),
    );
    expect(ink.highlightColor, Colors.transparent);
    await finger.up();
    await tester.pumpAndSettle();
    expect(size(), 1);
    expect(taps, 1);
  });
}
