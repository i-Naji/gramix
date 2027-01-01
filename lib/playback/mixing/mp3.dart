import 'dart:math';
import 'dart:typed_data';

import 'package:gramix/playback/mixing/bytes.dart';

/// An MP3 has no index, so this one grows while the file arrives. A jump into
/// what has not arrived yet starts at a guess, and is settled later.
class Mp3Frames implements Frames {
  Mp3Frames._(this._file, this._sound, this._next, this._kind, this._tag);

  final ByteSource _file;

  /// Where the first frame is, which may be the one with the tag.
  final int _sound;
  final _Head _kind;
  final _Tag? _tag;

  /// Where the next frame is expected.
  int _next;
  bool _done = false, _busy = false;

  /// For each frame its place, how far it reaches back into the ones before
  /// it, and how much it holds for the ones after it.
  final _at = <int>[], _back = <int>[], _holds = <int>[];

  static Future<Mp3Frames?> open(ByteSource file, [Stop? stop]) async {
    var at = 0;
    // Titles and pictures, sometimes more than once.
    while (at + 10 <= file.length) {
      final h = await file.read(at, 10, stop);
      if (h[0] != 0x49 || h[1] != 0x44 || h[2] != 0x33) break;
      at +=
          10 +
          ((h[6] & 127) << 21 |
              (h[7] & 127) << 14 |
              (h[8] & 127) << 7 |
              h[9] & 127) +
          (h[5] & 16 != 0 ? 10 : 0);
    }
    if (at >= file.length) return null;
    final b = await file.read(at, min(8192, file.length - at), stop);
    final i = _sync(b, null);
    if (i == null) return null;
    final head = _Head.of(b, i)!;
    final tag = _Tag.of(b, i, head);
    return Mp3Frames._(
      file,
      at + i,
      at + i + (tag == null ? 0 : head.bytes),
      head,
      tag,
    );
  }

  /// The first of three frames in a row.
  static int? _sync(Uint8List b, _Head? like) {
    for (var i = 0; i + 4 <= b.length; i++) {
      final first = _Head.of(b, i);
      if (first == null || like != null && !first.like(like)) continue;
      var at = i + first.bytes, ok = true;
      for (var n = 0; n < 2 && ok && at + 4 <= b.length; n++) {
        final h = _Head.of(b, at);
        ok = h != null && h.like(first);
        if (ok) at += h.bytes;
      }
      if (ok && at > i + first.bytes) return i;
    }
    return null;
  }

  int get _skip => _tag?.skip ?? 0;
  double _time(int frame) => (frame * _kind.samples - _skip) / _kind.rate;

  /// Every frame so far has the same bitrate.
  bool _same = true;

  bool get _steady => _tag?.steady ?? _same;

  /// The average size of a frame.
  double get _mean {
    final t = _tag;
    if (t != null && t.frames > 0) return (_file.length - _next0) / t.frames;
    // Some encoders leave frames a byte shorter, so what was seen is better.
    return _at.length > 100 ? (_next - _next0) / _at.length : _kind.mean;
  }

  int get _next0 => _tag == null ? _sound : _sound + _kind.bytes;

  @override
  double get seconds {
    final n = _done ? _at.length : _tag?.frames ?? 0;
    return _time(n > 0 ? n : (_file.length - _next0) ~/ _mean) -
        (_tag?.pad ?? 0) / _kind.rate;
  }

  @override
  Future<void> grow() async {
    if (_busy || _done) return;
    _busy = true;
    try {
      while (!_done) {
        final here = await _file.here(_next);
        if (here <= 2048 && _next + here < _file.length) break;
        final b = await _file.read(_next, min(1 << 18, here));
        final last = _next + b.length == _file.length;
        var i = 0;
        while (i + 10 <= b.length) {
          final h = _Head.of(b, i);
          if (h == null || !h.like(_kind)) {
            final skip = _sync(Uint8List.sublistView(b, i), _kind);
            if (skip == null) {
              // Not even in what is left of this part: a tag at the end.
              if (last) i = b.length;
              if (!last) i = max(i, b.length - 4096);
              break;
            }
            i += skip;
            continue;
          }
          if (i + h.bytes > b.length) break;
          _same = _same && h.mean == _kind.mean;
          _at.add(_next + i);
          _back.add(h.back(b, i));
          _holds.add(h.holds);
          i += h.bytes;
        }
        _next += i;
        if (last) _done = true;
        if (i == 0) break;
      }
    } finally {
      _busy = false;
    }
  }

  /// The first frame that gives sound if a decoder starts at [first]. Null if
  /// the frames known so far do not say.
  int? _heard(int first) {
    var held = 0;
    for (var i = first; i < _at.length; i++) {
      if (_back[i] <= min(511, held)) return i;
      held += _holds[i];
    }
    return null;
  }

  int _frameAt(int byte) {
    var lo = 0, hi = _at.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      _at[mid] < byte ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  @override
  double? settle(int byte) {
    final n = _frameAt(byte);
    // The frames after it say which one is heard first.
    if (n >= _at.length || _at[n] != byte) return null;
    final heard = _heard(n);
    return heard == null ? null : _time(heard);
  }

  /// Where to start to hear [frame] right. It needs the one before it, and
  /// that one its own data.
  int _before(int frame) {
    var first = max(0, frame - 2);
    while (first > 0 && (_heard(first) ?? frame) > frame - 1) {
      first--;
    }
    return first;
  }

  int _frame(double second) => (second * _kind.rate + _skip) ~/ _kind.samples;

  @override
  Future<Piece?> head(double seconds) async {
    await grow();
    final end = _frame(seconds) + 2;
    if (_at.length <= end && !_done) return null;
    return _piece(0, end);
  }

  @override
  Future<Piece?> tail(double seconds) async {
    await grow();
    if (!_done || _at.isEmpty) return null;
    final from = _frame(this.seconds - seconds).clamp(0, _at.length - 1);
    return _piece(_before(from), _at.length);
  }

  Future<Piece?> _piece(int first, int end) async {
    final heard = _heard(first);
    if (heard == null) return null;
    final to = end < _at.length ? _at[end] : _next;
    return (
      bytes: await _file.read(_at[first], to - _at[first]),
      begins: _time(heard),
      mp3: true,
    );
  }

  @override
  Future<Start> from(double second, [Stop? stop]) async {
    await grow();
    final want = _frame(second);
    if (want < 3)
      return (bytes: Rest(_file, _sound), begins: 0.0, unsure: null);
    if (want < _at.length || _done) {
      final first = _before(min(want, _at.length - 1));
      if (first == 0)
        return (bytes: Rest(_file, _sound), begins: 0.0, unsure: null);
      return (
        bytes: Rest(_file, _at[first]),
        begins: _time(_heard(first)!),
        unsure: null,
      );
    }
    final t = _tag;
    final near = !_steady && t != null && t.toc != null && t.frames > 0
        ? _sound + (t.place(want / t.frames) * (_file.length - _sound)).round()
        : _next0 + ((want - 2) * _mean).round();
    var at = near.clamp(_next0, max(_next0, _file.length - 4096)).toInt();
    var b = await _file.read(at, min(8192, _file.length - at), stop);
    var i = _sync(b, _kind);
    for (var n = 0; i == null; n++) {
      if (n == 8 || at + 4096 >= _file.length)
        throw const FormatException('no sound there');
      at += 4096;
      b = await _file.read(at, min(8192, _file.length - at), stop);
      i = _sync(b, _kind);
    }
    final n = _steady ? ((at + i - _next0) / _mean).round() : want;
    // The same rule as in [_heard], for the frames in this part.
    var held = 0, late = 0;
    for (var o = i; o + 10 <= b.length; late++) {
      final h = _Head.of(b, o);
      if (h == null || h.back(b, o) <= min(511, held)) break;
      held += h.holds;
      o += h.bytes;
    }
    return (
      bytes: Rest(_file, at + i),
      begins: _time(n + late),
      unsure: at + i,
    );
  }
}

class _Head {
  _Head(
    this.first,
    this.rate,
    this.samples,
    this.mean,
    this.bytes,
    this._crc,
    this._side,
  );

  /// Of the first kind of MPEG, not 2 or 2.5.
  final bool first;
  final int rate, samples, bytes, _crc, _side;

  /// The size without rounding.
  final double mean;

  bool like(_Head o) => first == o.first && rate == o.rate;

  int get holds => bytes - 4 - _crc - _side;

  int back(Uint8List b, int at) {
    final i = at + 4 + _crc;
    if (i + 1 >= b.length) return 0;
    return first ? b[i] << 1 | b[i + 1] >> 7 : b[i];
  }

  static _Head? of(Uint8List b, int i) {
    if (i + 4 > b.length || b[i] != 0xff || b[i + 1] & 0xe0 != 0xe0)
      return null;
    final kind = b[i + 1] >> 3 & 3, layer = b[i + 1] >> 1 & 3;
    final bits = b[i + 2] >> 4, speed = b[i + 2] >> 2 & 3;
    if (kind == 1 || layer != 1 || bits == 0 || bits == 15 || speed == 3)
      return null;
    final first = kind == 3;
    final rate =
        const [44100, 48000, 32000][speed] ~/
        (first
            ? 1
            : kind == 2
            ? 2
            : 4);
    final kbps = first
        ? const [
            0,
            32,
            40,
            48,
            56,
            64,
            80,
            96,
            112,
            128,
            160,
            192,
            224,
            256,
            320,
          ][bits]
        : const [
            0,
            8,
            16,
            24,
            32,
            40,
            48,
            56,
            64,
            80,
            96,
            112,
            128,
            144,
            160,
          ][bits];
    final samples = first ? 1152 : 576;
    final mono = b[i + 3] >> 6 == 3;
    return _Head(
      first,
      rate,
      samples,
      samples / 8 * kbps * 1000 / rate,
      samples ~/ 8 * kbps * 1000 ~/ rate + (b[i + 2] >> 1 & 1),
      b[i + 1] & 1 == 0 ? 2 : 0,
      first ? (mono ? 17 : 32) : (mono ? 9 : 17),
    );
  }
}

/// What an encoder wrote into a silent first frame.
class _Tag {
  _Tag(this.steady, this.frames, this.toc, this.skip, this.pad);

  /// Every frame has the same size.
  final bool steady;
  final int frames;
  final Uint8List? toc;

  /// Samples at the start and at the end that are not part of the song.
  final int skip, pad;

  /// Where in the file a part of the song is, both from 0 to 1.
  double place(double part) {
    final p = (part * 100).clamp(0.0, 99.999), i = p.floor();
    final a = toc![i], b = i < 99 ? toc![i + 1] : 256;
    return (a + (b - a) * (p - i)) / 256;
  }

  static _Tag? of(Uint8List b, int i, _Head h) {
    var at = i + 4 + h._side;
    if (at + 156 > b.length) return null;
    final name = String.fromCharCodes(b, at, at + 4);
    if (name != 'Xing' && name != 'Info') return null;
    final flags = b[at + 7];
    at += 8;
    var frames = 0;
    Uint8List? toc;
    if (flags & 1 != 0) {
      frames = ByteData.sublistView(b, at, at + 4).getUint32(0);
      at += 4;
    }
    if (flags & 2 != 0) at += 4;
    if (flags & 4 != 0) {
      toc = Uint8List.sublistView(b, at, at + 100);
      at += 100;
    }
    if (flags & 8 != 0) at += 4;
    var skip = 0, pad = 0;
    if (at + 24 <= b.length && b[at] != 0) {
      // The decoder itself is 529 samples late.
      skip = (b[at + 21] << 4 | b[at + 22] >> 4) + 529;
      pad = max(0, ((b[at + 22] & 15) << 8 | b[at + 23]) - 529);
    }
    return _Tag(name == 'Info', frames, toc, skip, pad);
  }
}
