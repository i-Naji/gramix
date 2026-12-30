import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';

void main() {
  test('the theme is the one of the phone until another is chosen', () async {
    final folder = Directory.systemTemp.createTempSync('gramix-settings-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final box = ProviderContainer(
      overrides: [
        foldersProvider.overrideWithValue(
          () async => (data: folder.path, cache: folder.path),
        ),
      ],
    );
    addTearDown(box.dispose);
    expect(box.read(themeModeProvider), ThemeMode.system);
    final settings = box.read(settingsProvider.notifier);
    await settings.set('theme', 'light');
    expect(box.read(themeModeProvider), ThemeMode.light);
    await settings.set('theme', 'something else');
    expect(box.read(themeModeProvider), ThemeMode.system);
  });

  test('captions stay off until chosen, and the choice is kept', () async {
    final folder = Directory.systemTemp.createTempSync('gramix-settings-');
    addTearDown(() => folder.deleteSync(recursive: true));
    ProviderContainer open() {
      final box = ProviderContainer(
        overrides: [
          foldersProvider.overrideWithValue(
            () async => (data: folder.path, cache: folder.path),
          ),
        ],
      );
      addTearDown(box.dispose);
      return box;
    }

    final first = open();
    expect(first.read(showPostsProvider), isFalse);
    await first.read(settingsProvider.notifier).set('posts', true);
    final second = open()..listen(showPostsProvider, (_, _) {});
    for (var i = 0; i < 100 && !second.read(showPostsProvider); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(second.read(showPostsProvider), isTrue);
    final third = open();
    await third.read(settingsProvider.notifier).set('order chat 1', 'views');
    expect(third.read(showPostsProvider), isTrue);
    await third.read(settingsProvider.notifier).forget('order');
    expect(third.read(settingsProvider), {'posts': true});
    final last = open();
    await last.read(settingsProvider.notifier).loaded;
    expect(last.read(settingsProvider), {'posts': true});
    await last.read(settingsProvider.notifier).set('order chat 1', 'views');
    Directory('${folder.path}/settings.json.part').createSync();
    await last.read(settingsProvider.notifier).forget('order');
    expect(File('${folder.path}/settings.json').existsSync(), isFalse);
  });
}
