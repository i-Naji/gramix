import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';

/// The settings that differ from the defaults, by name.
final settingsProvider = NotifierProvider<Settings, Map<String, Object?>>(
  Settings.new,
);

/// Captions and comments next to songs. Off by default.
final showPostsProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider.select((s) => s['posts'] == true)),
);

/// The small player stays at one row.
final oneRowProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider.select((s) => s['oneRow'] == true)),
);

/// The end of a song blends into the next one. Off by default.
final mixesProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider.select((s) => s['mix'] == true)),
);

final glassProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider.select((s) => s['glass'] != false)),
);

final themeModeProvider = Provider<ThemeMode>(
  (ref) =>
      ThemeMode.values.asNameMap()[ref.watch(
        settingsProvider.select((s) => s['theme']),
      )] ??
      ThemeMode.system,
);

String speedKey(int chat) => 'speed $chat';
double? savedSpeed(Map<String, Object?> settings, int chat) =>
    switch (settings[speedKey(chat)]) {
      final num speed => speed.toDouble(),
      _ => null,
    };

class Settings extends Notifier<Map<String, Object?>> {
  Future<bool> _saving = Future.value(true);
  late Future<void> _loaded;

  Future<void> get loaded => _loaded;

  Future<File> _file() async =>
      File('${(await ref.read(foldersProvider)()).data}/settings.json');

  @override
  Map<String, Object?> build() {
    _loaded = _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final text = await (await _file()).readAsString();
      final saved = (jsonDecode(text) as Map).cast<String, Object?>();
      if (ref.mounted) state = {...saved, ...state};
    } catch (_) {
      // Nothing was changed yet.
    }
  }

  Future<bool> _save() async {
    await _loaded;
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsString(jsonEncode(state), flush: true);
      await part.rename(file.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> set(String name, Object? value) {
    state = {...state, name: value};
    return _later();
  }

  /// Drops all settings whose name starts with [prefix].
  Future<void> forget(String prefix) async {
    final file = await _file();
    if (!file.existsSync() && !state.keys.any((k) => k.startsWith(prefix))) {
      return;
    }
    await _loaded;
    if (!ref.mounted) return;
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!key.startsWith(prefix)) key: value,
    };
    if (!await _later() && file.existsSync()) await file.delete();
  }

  Future<bool> _later() => _saving = _saving.then((_) => _save());
}
