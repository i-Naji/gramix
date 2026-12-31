import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:gramix/data/telegram/telegram.dart';

/// Downloads one file like TDLib: one window, parts out of order.
class FakeTdlib {
  FakeTdlib._(this.folder, this.data, this.path);

  static Future<FakeTdlib> create(int size) {
    final random = Random(7);
    return of(
      Uint8List.fromList([for (var i = 0; i < size; i++) random.nextInt(200)]),
    );
  }

  static Future<FakeTdlib> of(Uint8List data) async {
    final size = data.length;
    final folder = await Directory.systemTemp.createTemp('gramix-bytes-');
    final path = '${folder.path}/song.part';
    await File(path).writeAsBytes(Uint8List(size)..fillRange(0, size, junk));
    return FakeTdlib._(folder, data, path);
  }

  static const junk = 0xEE, part = 16 * 1024;
  final Directory folder;
  final Uint8List data;
  String path;
  final requests = <Json>[];
  final _updates = StreamController<Json>.broadcast();
  final _have = <int>{};
  Timer? _timer;
  int offset = 0, limit = 0;
  bool active = false, online = true;

  /// [burst] parts arrive [every] so often.
  Duration every = const Duration(milliseconds: 1);
  int burst = 4;

  int failures = 0;

  /// Parts whose connection hangs, until the download is started again.
  final stuck = <int>{};

  Song get song => Song(
    messageId: 1,
    fileId: 5,
    size: data.length,
    duration: 100,
    title: 'Song',
    mime: 'audio/mpeg',
  );
  Stream<Json> get updates => _updates.stream;
  Iterable<Json> sent(String type) => requests.where((r) => r['@type'] == type);
  int get _parts => (data.length / part).ceil();
  bool get complete => _have.length == _parts;

  int prefix(int from) {
    if (from >= data.length) return 0;
    var at = from ~/ part;
    while (at < _parts && _have.contains(at)) {
      at++;
    }
    return max(0, min(at * part, data.length) - from);
  }

  Json get file => {
    '@type': 'file',
    'id': 5,
    'local': {
      'path': path,
      'is_downloading_active': active,
      'is_downloading_completed': complete,
      'download_offset': offset,
      'downloaded_prefix_size': prefix(offset),
      'downloaded_size': _have.length * part,
    },
  };

  Future<Json> call(Json r) async {
    requests.add(r);
    await Future<void>.delayed(Duration.zero);
    switch (r['@type']) {
      case 'getFile':
        return file;
      case 'getFileDownloadedPrefixSize':
        return {'size': prefix(r['offset'] as int)};
      case 'downloadFile':
        offset = r['offset'] as int;
        limit = r['limit'] as int;
        active = true;
        _timer ??= Timer.periodic(every, _tick);
        return file;
      case 'cancelDownloadFile':
        active = false;
        stuck.clear();
    }
    return {'@type': 'ok'};
  }

  void _tick(Timer _) {
    if (!active || !online) return;
    if (failures > 0) {
      failures--;
      active = false;
      _updates.add(file);
      return;
    }
    final end = limit == 0 ? data.length : min(offset + limit, data.length);
    for (var n = 0; n < burst; n++) {
      var at = offset ~/ part;
      while (at * part < end && (_have.contains(at) || stuck.contains(at))) {
        at++;
      }
      if (at * part >= end) {
        active = stuck.isNotEmpty;
        break;
      }
      final from = at * part, to = min(from + part, data.length);
      File(path).openSync(mode: FileMode.append)
        ..setPositionSync(from)
        ..writeFromSync(data, from, to)
        ..closeSync();
      _have.add(at);
    }
    _updates.add(file);
  }

  Future<void> dispose() async {
    _timer?.cancel();
    await _updates.close();
    await folder.delete(recursive: true);
  }
}
