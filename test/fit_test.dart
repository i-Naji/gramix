import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/library/chat_header.dart';

void main() {
  Future<double> pick(WidgetTester tester, Size size) async {
    late double got;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size),
        child: Builder(
          builder: (context) {
            got = context.fit(54, 48);
            return const SizedBox();
          },
        ),
      ),
    );
    return got;
  }

  testWidgets('only a narrow phone gets the smaller size', (tester) async {
    expect(await pick(tester, const Size(360, 800)), 48);
    expect(await pick(tester, const Size(384, 850)), 48);
    expect(await pick(tester, const Size(412, 915)), 54);
    expect(await pick(tester, const Size(800, 1280)), 54);
    expect(await pick(tester, const Size(800, 360)), 48);
  });

  testWidgets('a smaller chip is as easy to hit', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: gramixTheme(),
        home: Scaffold(
          body: ListView(
            children: [
              Pills(
                values: const ['All'],
                value: 'All',
                label: (name) => name,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(AnimatedContainer)).height, lessThan(36));
    final chip = tester.getSize(find.byType(Pill));
    expect(chip.height, 48);
    expect(chip.width, greaterThanOrEqualTo(48));
  });

  testWidgets('the title of a chat stays below the buttons, large too', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final list = ScrollController();
    addTearDown(list.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: gramixTheme(),
          builder: (_, page) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: page!,
          ),
          home: Scaffold(
            body: CustomScrollView(
              controller: list,
              slivers: const [
                ChatHeader(
                  Chat(1, 'Night Drive', kind: ChatKind.channel),
                  title: 'Night Drive',
                  detail: '42 songs',
                ),
                SliverToBoxAdapter(child: SizedBox(height: 2000)),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('42 songs'), findsOneWidget);
    for (var at = 0.0; at < 140; at += 5) {
      list.jumpTo(at);
      await tester.pump();
      if (find.text('42 songs').evaluate().isEmpty) continue;
      expect(
        tester.getTopLeft(find.text('Night Drive')).dy,
        greaterThanOrEqualTo(kToolbarHeight),
        reason: 'after $at',
      );
    }
  });
}
