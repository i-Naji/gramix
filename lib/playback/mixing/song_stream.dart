import 'dart:async';
import 'dart:math';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/m4a.dart';
import 'package:gramix/playback/mixing/mp3.dart';

/// Plays a song while it still arrives, and knows exactly which part sounds.
class SongStream {
  SongStream._(this._frames) {
    _look = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_settle()),
    );
  }

  /// Null if the song can only be played as a whole file.
  static Future<SongStream?> open(ByteSource file, Stop stop) async {
    final frames = await _retry((stop) => framesOf(file, stop), stop);
    return frames == null ? null : SongStream._(frames);
  }

  final Frames _frames;
  late final Timer _look;

  /// All that were prepared and not closed yet.
  final _parts = <SongPart>{};

  /// How many tracks play this song.
  int users = 0;
  bool _closed = false;

  double get seconds => _frames.seconds;

  /// A new decoder with the sound at [second] ready. Null if it was stopped.
  Future<SongPart?> prepare(double second, Stop stop) async {
    SongPart? part;
    try {
      final to = second.clamp(0.0, max(0.0, seconds - 0.05)).toDouble();
      final start = await _retry((stop) => _frames.from(to, stop), stop);
      if (stop.on || _closed) return null;
      _parts.add(part = SongPart._(start, _parts.remove));
      if (!await part.ready(to, stop) || stop.on || _closed) return null;
      final done = part;
      part = null;
      return done;
    } on Stopped {
      return null;
    } finally {
      await part?.close();
    }
  }

  Future<void> _settle() async {
    try {
      await _frames.grow();
    } catch (_) {
      // The next look tries it again.
      return;
    }
    for (final p in _parts.toList()) {
      final at = p.unsure;
      if (at == null) continue;
      final begins = _frames.settle(at);
      if (begins == null) continue;
      final by = begins - p.begins;
      p
        ..begins = begins
        ..unsure = null
        ..onMoved?.call(by);
    }
  }

  Future<void> close() async {
    _closed = true;
    _look.cancel();
    for (final p in _parts.toList()) {
      await p.close();
    }
  }
}

/// Null for other kinds of files.
Future<Frames?> framesOf(ByteSource file, Stop stop) async {
  final head = await file.read(0, min(12, file.length), stop);
  return M4aStream.isM4a(head)
      ? await M4aStream.open(file, stop)
      : await Mp3Frames.open(file, stop);
}

/// Asks again if a read fails, until it is stopped: the network may come back.
/// Whoever gives the bytes says when that takes too long.
Future<T> _retry<T>(Future<T> Function(Stop) read, Stop stop) async {
  for (var n = 0; !stop.on; n++) {
    final once = Stop(stop);
    try {
      return await read(once).timeout(const Duration(seconds: 40));
    } on FormatException {
      rethrow;
    } catch (_) {
      if (stop.on) break;
    } finally {
      once.on = true;
    }
    await Future<void>.delayed(
      Duration(milliseconds: min(4000, 250 << min(n, 4))),
    );
  }
  throw const Stopped();
}

/// One decoder, started somewhere in the song.
class SongPart {
  SongPart._(Start start, this._gone)
    : _bytes = start.bytes,
      begins = start.begins,
      unsure = start.unsure {
    source = SoLoud.instance.setPullBufferStream(
      audioSizeBytes: _bytes.length,
      bufferSizeBytes: 16 << 20,
      // Ask for more once less than about 35 s are left, not only 9.
      bufferTriggerPosition: 0.25,
      onBuffering: (on, _, _) {
        if (!_stop.on) onWaiting?.call(on);
      },
      onMoreDataIsNeeded: _more,
    );
  }

  final ByteSource _bytes;
  final _stop = Stop();
  late final AudioSource source;
  final void Function(SongPart) _gone;

  /// [begins] was corrected by some seconds.
  void Function(double by)? onMoved;

  /// The sound pauses for more data, or goes on.
  void Function(bool on)? onWaiting;
  double begins;
  int? unsure;
  int _asked = -1;

  /// The last piece is with the player.
  bool _all = false;

  double get _have =>
      SoLoud.instance.getPullBufferTimeRange(source).endTime.inMicroseconds /
      1e6;

  /// The song can be heard up to here without waiting.
  double get covered =>
      _stop.on ? begins : (_all ? double.infinity : begins + _have);

  /// Where the song really ends. Null while that is not known from here.
  double? get ends => unsure != null && _all ? begins + _have : null;

  /// Waits until the sound at [second] is decoded. False if it was stopped.
  Future<bool> ready(double second, Stop stop) async {
    var last = -1.0;
    final still = Stopwatch()..start();
    while (!stop.on && !_stop.on) {
      final have = _have;
      if (have > second - begins + (_all ? 0 : 0.6)) return true;
      if (!_all || have != last) {
        last = have;
        still.reset();
      } else if (still.elapsedMilliseconds > 1000) {
        // All of it is decoded, so it is shorter than the file says.
        if (have > 0) return true;
        throw const FormatException('no sound there');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return false;
  }

  Future<void> _more(int offset) async {
    if (_stop.on || offset >= _bytes.length) return;
    _asked = offset;
    try {
      // Small, so that on a slow line each piece plays before the next is due.
      final want = min(1 << 14, _bytes.length - offset);
      final part = await _retry(
        (stop) => _bytes.read(offset, want, stop),
        _stop,
      );
      if (_stop.on || _asked != offset) return;
      SoLoud.instance.addPullBufferDataStream(source, part, offset: offset);
      _all = offset + part.length >= _bytes.length;
    } on Stopped {
      return;
    }
  }

  Future<void> close() async {
    if (_stop.on) return;
    _stop.on = true;
    _gone(this);
    await SoLoud.instance.disposeSource(source);
  }
}
