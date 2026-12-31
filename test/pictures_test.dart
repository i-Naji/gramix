import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/theme.dart';

import 'fake_client.dart';

const _pixel = 'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';

class _Session extends SessionController {
  int asked = 0;
  void connection(String name) => state = state.copyWith(connection: name);
  @override
  SessionState build() => const SessionState(
    stage: SessionStage.ready,
    connection: 'connectionStateWaitingForNetwork',
  );
  final photos = _Photos();
  @override
  TelegramClient? get client => photos;
  @override
  Future<Uri?> cover(Song song) async {
    asked++;
    return null;
  }
}

class _Photos extends FakeClient {
  final wanted = <int>[];
  @override
  Future<Uri?> chatPhoto(int chatId) async {
    wanted.add(chatId);
    return null;
  }
}

void main() {
  testWidgets('a chat without a tiny photo is asked for a sharp one', (
    tester,
  ) async {
    final session = _Session();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith(() => session)],
        child: MaterialApp(
          theme: gramixTheme(),
          home: const ChatArt(Chat(5, '\u{1ccd6}bc')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(session.photos.wanted, [5]);
    expect(find.text('A'), findsOneWidget);
  });

  testWidgets('a cover missed offline is asked for again', (tester) async {
    final session = _Session();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith(() => session)],
        child: MaterialApp(
          theme: gramixTheme(),
          home: SongArt(
            Song(
              messageId: 1,
              size: 1,
              duration: 1,
              title: 'A',
              mime: 'audio/mpeg',
              uniqueId: 'a',
              tinyCover: base64Decode(_pixel),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(session.asked, 1);
    session.connection('connectionStateReady');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(session.asked, 2);
  });

  testWidgets('the same picture is not decoded again', (tester) async {
    MemoryImage shown() =>
        tester.widget<Image>(find.byType(Image)).image as MemoryImage;
    Future<void> show(String picture) => tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith(_Session.new)],
        child: MaterialApp(
          theme: gramixTheme(),
          home: ChatArt(Chat(5, 'abc', photo: base64Decode(picture))),
        ),
      ),
    );
    await show(_pixel);
    final before = shown();
    await show(_pixel);
    expect(shown(), before);
    await show('R0lGODlhAQABAIAAAP///////yH5BAEAAAAALAAAAAABAAEAAAIBRAA7');
    expect(shown(), isNot(before));
    await tester.pump(const Duration(seconds: 1));
  });
}
