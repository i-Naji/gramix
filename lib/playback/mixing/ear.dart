import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:gramix/playback/mixing/analysis.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/song_stream.dart';
import 'package:gramix/playback/mixing/sound.dart';
import 'package:path_provider/path_provider.dart';

/// What is known about a song so far.
class Notes {
  Side? start, end;

  /// How often each part could not be heard.
  int _noStart = 0, _noEnd = 0;

  /// Null while nothing is known.
  double? get loudness => switch ((start, end)) {
    (final Side s, final e) => loudnessOf(s, e),
    (null, final Side e) => loudnessOf(e),
    _ => null,
  };

  bool _open(bool first) =>
      first ? start == null && _noStart < 2 : end == null && _noEnd < 2;
}

typedef _Job = ({
  TransferableTypedData weights,
  TransferableTypedData bytes,
  double begins,
  bool mp3,
  double seconds,
  bool first,
});

/// Listens to the starts and ends of songs, one at a time and away from the
/// main thread, and remembers what it heard.
class Ear {
  Ear({
    Future<Directory> Function()? folder,
    Future<ByteData> Function()? weights,
  }) : _folder = folder ?? _cache,
       _weights = weights ?? (() => rootBundle.load('assets/beats/beats.bin'));

  static Future<Directory> _cache() async =>
      Directory('${(await getApplicationCacheDirectory()).path}/mixes');

  final Future<Directory> Function() _folder;
  final Future<ByteData> Function() _weights;
  final _known = <String, Notes>{};
  final _frames = <String, (ByteSource, Frames)>{};
  bool _busy = false;

  /// Grows with everything that was heard.
  int get version => _version;
  int _version = 0;

  Notes? operator [](String key) => _known[key];

  /// Grows when an account leaves.
  int _owner = 0;

  /// Forgets all songs, also the one it listens to now. The files are deleted
  /// by whoever calls this.
  void forget() {
    _owner++;
    _version++;
    _known.clear();
    _frames.clear();
  }

  /// The files of the last 3000 songs, about 7 MB.
  static const _most = 3000;

  Future<File> _file(String key) async =>
      File('${(await _folder()).path}/${Uri.encodeComponent(key)}.json');

  Future<Notes> _read(String key) async {
    final notes = Notes(), owner = _owner;
    try {
      final file = await _file(key);
      if (file.existsSync()) {
        final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        Side? side(Object? j) =>
            j == null ? null : Side.of(j as Map<String, dynamic>);
        if (j['version'] == 1) {
          notes
            ..start = side(j['start'])
            ..end = side(j['end']);
          _version++;
        }
      }
    } catch (_) {
      // It is heard again.
    }
    if (owner != _owner) return notes;
    if (_known.length > 200) _known.remove(_known.keys.first);
    return _known[key] = notes;
  }

  Future<void> _write(String key, Notes notes, int owner) async {
    try {
      final file = await _file(key);
      if (owner != _owner) return;
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsString(
        jsonEncode({
          'version': 1,
          'start': notes.start?.toJson(),
          'end': notes.end?.toJson(),
        }),
      );
      if (owner != _owner) {
        await part.delete();
        return;
      }
      await part.rename(file.path);
      if (Random().nextInt(100) > 0) return;
      final all = [
        await for (final f in file.parent.list())
          if (f is File) (f, (await f.stat()).modified),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      for (final (old, _) in all.skip(_most)) {
        await old.delete();
      }
    } catch (_) {
      // Without space it is only known until the app is closed.
    }
  }

  /// Listens to the start or the end of a song, if that is on the phone and
  /// nothing else is being heard. True if it knows something new.
  Future<bool> hear(String key, ByteSource file, {required bool first}) async {
    if (_busy) return false;
    _busy = true;
    Notes? notes;
    final owner = _owner;
    try {
      final before = _version;
      notes = _known[key] ?? await _read(key);
      if (!notes._open(first)) return _version != before;
      // Another reader of the same song may be closed by now.
      final old = _frames[key];
      final frames = old?.$1 == file
          ? old!.$2
          : await _opened(file) ?? const _None();
      if (owner != _owner) return false;
      _frames[key] = (file, frames);
      if (_frames.length > 3) _frames.remove(_frames.keys.first);
      final piece = await (first
          ? frames.head(headLength)
          : frames.tail(tailLength));
      if (piece == null) {
        if (frames is _None) first ? notes._noStart = 2 : notes._noEnd = 2;
        return false;
      }
      final weights = await _weights();
      final side = await _run((
        weights: TransferableTypedData.fromList([weights]),
        bytes: TransferableTypedData.fromList([piece.bytes]),
        begins: piece.begins,
        mp3: piece.mp3,
        seconds: frames.seconds,
        first: first,
      ));
      if (owner != _owner) return false;
      if (side == null) {
        first ? notes._noStart = 2 : notes._noEnd = 2;
        return false;
      }
      first ? notes.start = side : notes.end = side;
      _version++;
      await _write(key, notes, owner);
      return true;
    } catch (_) {
      if (notes != null) first ? notes._noStart++ : notes._noEnd++;
      return false;
    } finally {
      _busy = false;
    }
  }

  static Future<Frames?> _opened(ByteSource file) =>
      framesOf(file, Stop()).timeout(const Duration(seconds: 20));

  static Future<Side?> _run(_Job job) =>
      Isolate.run(() => _hear(job), debugName: 'ear');

  static Side? _hear(_Job job) {
    final piece = (
      bytes: job.bytes.materialize().asUint8List(),
      begins: job.begins,
      mp3: job.mp3,
    );
    final from = job.first ? 0 : max(0, (job.seconds - tailLength).ceil());
    final sound = Sound.of(
      piece,
      from,
      job.first ? min(headLength, job.seconds) : job.seconds,
    );
    if (sound == null) return null;
    BeatFinder? finder;
    try {
      finder = BeatFinder(job.weights.materialize().asUint8List());
      return job.first ? hearStart(sound, finder) : hearEnd(sound, finder);
    } finally {
      finder?.close();
      sound.close();
    }
  }
}

/// A file of another kind.
class _None implements Frames {
  const _None();
  @override
  double get seconds => 0;
  @override
  Future<void> grow() async {}
  @override
  double? settle(int byte) => null;
  @override
  Future<Start> from(double second, [Stop? stop]) => throw UnimplementedError();
  @override
  Future<Piece?> head(double seconds) async => null;
  @override
  Future<Piece?> tail(double seconds) async => null;
}
