import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// What happened with the connection, to find out why something failed. It
/// only has fixed words, times and error codes: no chats, songs, numbers,
/// addresses or texts of Telegram, which can repeat what was sent.
class EventLog extends ChangeNotifier {
  EventLog(this._file, {this.calm = const Duration(seconds: 2)});
  final Future<File> Function() _file;

  /// How long to wait after an event before it is saved.
  final Duration calm;

  static const most = 400;

  /// Longer answers are worth a line.
  static const slow = Duration(seconds: 5);

  final _lines = <String>[];
  String? _last;
  int _times = 0;
  Timer? _soon;
  bool _loaded = false;
  Future<void>? _loading;
  Future<void> _saving = Future.value();

  /// Oldest first.
  List<String> get lines => List.unmodifiable(_lines);

  /// Gets what was saved when the app ran before.
  Future<void> load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  Future<void> _read() async {
    if (_loaded) return;
    try {
      final file = await _file();
      if (file.existsSync()) {
        final old = utf8.decode(await file.readAsBytes(), allowMalformed: true);
        _lines.insertAll(0, const LineSplitter().convert(old));
        _cut();
        notifyListeners();
      }
      _loaded = true;
    } catch (_) {
      // The next save tries it again.
    }
  }

  void add(String what) {
    final now = DateTime.now().toIso8601String().substring(0, 19);
    final line = '${now.replaceFirst('T', ' ')}  $what';
    if (what == _last && _lines.isNotEmpty) {
      _lines.last = '$line  ×${++_times}';
    } else {
      _last = what;
      _times = 1;
      _lines.add(line);
    }
    _cut();
    notifyListeners();
    _soon ??= Timer(calm, () {
      _soon = null;
      unawaited(save());
    });
  }

  /// Notes a request that failed or took long. [lost] says why there was no
  /// answer.
  void request(String type, Duration took, {int? code, String? lost}) {
    // That is how Telegram says that a list of chats is complete.
    if (type == 'loadChats' && code == 404) code = null;
    final why = lost ?? (code == null ? null : 'error $code');
    if (why == null && took < slow) return;
    final seconds = (took.inMilliseconds / 1000).toStringAsFixed(1);
    // Without the time of quick ones, so that equal lines become one.
    add([type, ?why, if (took >= slow) '$seconds s'].join(', '));
  }

  void _cut() {
    if (_lines.length > most) _lines.removeRange(0, _lines.length - most);
  }

  Future<void> save() => _saving = _saving.then((_) async {
    try {
      await load();
      // It would replace lines that are only in the file.
      if (!_loaded) return;
      final file = await _file();
      await file.parent.create(recursive: true);
      final next = File('${file.path}.new');
      await next.writeAsString(_lines.map((l) => '$l\n').join(), flush: true);
      await next.rename(file.path);
    } catch (_) {
      // Without space it is only known until the app is closed.
    }
  });

  Future<void> clear() async {
    _soon?.cancel();
    _soon = null;
    await load();
    // What is still in the file must not come back, also if it can't be
    // deleted now.
    _loaded = true;
    await _saving;
    _lines.clear();
    _last = null;
    for (final end in ['', '.new']) {
      try {
        final file = File('${(await _file()).path}$end');
        if (file.existsSync()) await file.delete();
      } catch (_) {
        // The next save writes it anew.
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }
}
