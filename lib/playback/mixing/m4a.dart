import 'dart:math';
import 'dart:typed_data';

import 'package:gramix/playback/mixing/bytes.dart';

/// Shows an M4A file as an ADTS stream, which can be played from the start
/// or from any frame without the rest of the file. Only the index and the
/// frames that are asked for are read.
class M4aStream implements ByteSource, Frames {
  M4aStream._(
    this._file,
    this._at,
    this._starts,
    this._header,
    this.rate,
    this.frame,
    this.delay,
    this.seconds,
  );

  final ByteSource _file;

  /// Where each frame is in the file.
  final List<int> _at;

  /// Where each frame begins in the stream, and the end of the last one.
  final List<int> _starts;
  final Uint8List _header;

  /// Samples in a second, and in a frame.
  final int rate, frame;

  /// Silence that the encoder put at the start, and the length without it.
  final double delay;
  @override
  final double seconds;

  @override
  int get length => _starts.last;

  @override
  Future<int> here(int offset) async => 0;

  @override
  Future<void> grow() async {}

  @override
  double? settle(int byte) => null;

  static bool isM4a(Uint8List head) =>
      head.length >= 8 && String.fromCharCodes(head, 4, 8) == 'ftyp';

  /// Null if it is not a file that can be shown this way: another codec, or
  /// one in fragments.
  static Future<M4aStream?> open(ByteSource file, [Stop? stop]) async {
    var at = 0;
    while (at + 8 <= file.length) {
      final h = ByteData.sublistView(
        await file.read(at, min(16, file.length - at), stop),
      );
      final type = _type(h, 4);
      var size = h.getUint32(0), head = 8;
      if (size == 1 && h.lengthInBytes >= 16) {
        size = h.getUint64(8);
        head = 16;
      } else if (size == 0) {
        size = file.length - at;
      }
      if (size < head || at + size > file.length) return null;
      if (type == 'moov') {
        // Far more than the index of the longest song.
        if (size > 32 << 20) return null;
        try {
          return _index(
            file,
            ByteData.sublistView(await file.read(at + head, size - head, stop)),
          );
        } on RangeError {
          return null;
        }
      }
      at += size;
    }
    return null;
  }

  static String _type(ByteData d, int at) =>
      String.fromCharCodes([for (var i = 0; i < 4; i++) d.getUint8(at + i)]);

  /// The boxes inside [d], by name.
  static Iterable<(String, ByteData)> _boxes(ByteData d, [int from = 0]) sync* {
    var at = from;
    while (at + 8 <= d.lengthInBytes) {
      var size = d.getUint32(at), head = 8;
      if (size == 1) {
        size = d.getUint64(at + 8);
        head = 16;
      } else if (size == 0) {
        size = d.lengthInBytes - at;
      }
      if (size < head || at + size > d.lengthInBytes) return;
      yield (_type(d, at + 4), ByteData.sublistView(d, at + head, at + size));
      at += size;
    }
  }

  static ByteData? _find(ByteData d, String path) {
    ByteData? now = d;
    for (final name in path.split('/')) {
      now = _boxes(now!).where((b) => b.$1 == name).firstOrNull?.$2;
      if (now == null) return null;
    }
    return now;
  }

  static M4aStream? _index(ByteSource file, ByteData moov) {
    if (_find(moov, 'mvex') != null) return null;
    final movie = _find(moov, 'mvhd');
    for (final (name, trak) in _boxes(moov)) {
      if (name != 'trak') continue;
      final kind = _find(trak, 'mdia/hdlr');
      if (kind == null || _type(kind, 8) != 'soun') continue;
      final table = _find(trak, 'mdia/minf/stbl');
      final about = table == null ? null : _find(table, 'stsd');
      final times = table == null ? null : _find(table, 'stts');
      final sizes = table == null ? null : _find(table, 'stsz');
      final groups = table == null ? null : _find(table, 'stsc');
      final near = table == null ? null : _find(table, 'stco'),
          far = table == null ? null : _find(table, 'co64');
      final clock = _find(trak, 'mdia/mdhd');
      if (about == null ||
          sizes == null ||
          groups == null ||
          (near ?? far) == null ||
          clock == null)
        return null;
      final entry = _boxes(about, 8).firstOrNull;
      if (entry == null || entry.$1 != 'mp4a') return null;
      final sound = entry.$2;
      final version = sound.getUint16(8);
      final config = _config(
        _boxes(
          sound,
          28 +
              (version == 1
                  ? 16
                  : version == 2
                  ? 36
                  : 0),
        ),
      );
      if (config == null) return null;
      final (object, index, channels, rate, frame) = config;

      final count = sizes.getUint32(8), same = sizes.getUint32(4);
      final chunks = (near ?? far)!.getUint32(4);
      // Before any memory is taken for them: does the file have so many? And
      // is it less than half a day?
      if (count > 2000000) return null;
      if (count >
          (same == 0 ? (sizes.lengthInBytes - 12) ~/ 4 : file.length ~/ same))
        return null;
      final at = List.filled(count, 0), starts = List.filled(count + 1, 0);
      var n = 0;
      final rows = groups.getUint32(4);
      for (var r = 0; r < rows && n < count; r++) {
        final first = groups.getUint32(8 + r * 12) - 1,
            each = groups.getUint32(12 + r * 12);
        final last = r + 1 < rows
            ? groups.getUint32(8 + (r + 1) * 12) - 1
            : chunks;
        if (first < 0 || last > chunks || each == 0) return null;
        for (var c = first; c < last && n < count; c++) {
          var place = near != null
              ? near.getUint32(8 + c * 4)
              : far!.getUint64(8 + c * 8);
          for (var i = 0; i < each && n < count; i++, n++) {
            final size = same != 0 ? same : sizes.getUint32(12 + n * 4);
            // The length in the header has 13 bits.
            if (size == 0 || size + 7 > 8191 || place + size > file.length)
              return null;
            at[n] = place;
            starts[n + 1] = starts[n] + size + 7;
            place += size;
          }
        }
      }
      if (n != count || n == 0) return null;

      final wide = clock.getUint8(0) == 1;
      final ticks = clock.getUint32(wide ? 20 : 12);
      if (ticks == 0 || !_even(times, count, ticks)) return null;
      final total = wide ? clock.getUint64(24) : clock.getUint32(16);
      var delay = 0.0, seconds = total / ticks;
      final edits = _find(trak, 'edts/elst');
      if (edits != null && edits.getUint32(4) > 0) {
        // One that cuts the silence of the encoder. More of them, or a pause
        // at the start, would need more than a start and a length.
        final long = edits.getUint8(0) == 1;
        final play = long ? edits.getUint64(8) : edits.getUint32(8);
        final from = long ? edits.getInt64(16) : edits.getInt32(12);
        final scale = movie?.getUint32(movie.getUint8(0) == 1 ? 20 : 12) ?? 0;
        final speed = edits.getUint32(long ? 24 : 16);
        if (edits.getUint32(4) > 1 ||
            from < 0 ||
            scale == 0 ||
            speed != 0x10000)
          return null;
        delay = from / ticks;
        seconds = play > 0 ? play / scale : seconds - delay;
      }
      final gap = _gap(moov);
      if (delay == 0 && gap != null) {
        delay = gap.$1 / rate;
        seconds -= (gap.$1 + gap.$2) / rate;
      }
      final head = Uint8List(7)
        ..[0] = 0xff
        ..[1] = 0xf1
        ..[2] = (object - 1) << 6 | index << 2 | channels >> 2
        ..[3] = (channels & 3) << 6
        ..[5] = 0x1f
        ..[6] = 0xfc;
      // Some say that they are longer than their sound.
      seconds = min(seconds, count * frame / rate - delay);
      if (seconds <= 0) return null;
      return M4aStream._(file, at, starts, head, rate, frame, delay, seconds);
    }
    return null;
  }

  /// Every frame lasts as long as the others. Real files have a few with
  /// another time, which players ignore, so half a second may be off.
  static bool _even(ByteData? times, int count, int ticks) {
    if (times == null) return false;
    final rows = times.getUint32(4);
    var most = 0, step = 0, n = 0, sum = 0;
    for (var i = 0; i < rows; i++) {
      final many = times.getUint32(8 + i * 8),
          each = times.getUint32(12 + i * 8);
      if (many > most) (most, step) = (many, each);
      n += many;
      sum += many * each;
    }
    return n == count && (sum - step * count).abs() <= ticks / 2;
  }

  /// The silence at the start and at the end in samples, as Apple writes it.
  static (int, int)? _gap(ByteData moov) {
    final b = Uint8List.sublistView(moov);
    final name = 'iTunSMPB'.codeUnits;
    for (var i = 0; i + 80 < b.length; i++) {
      if (b[i] != name[0]) continue;
      var n = 1;
      while (n < name.length && b[i + n] == name[n]) {
        n++;
      }
      if (n < name.length) continue;
      final text = String.fromCharCodes(b, i + 8, min(b.length, i + 100));
      final m = RegExp(
        r' 0{8} ([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8}) ',
      ).firstMatch(text);
      return m == null
          ? null
          : (int.parse(m[1]!, radix: 16), int.parse(m[2]!, radix: 16));
    }
    return null;
  }

  /// Object type, rate index, channels, samples in a second and in a frame.
  static (int, int, int, int, int)? _config(
    Iterable<(String, ByteData)> boxes,
  ) {
    ByteData? d;
    for (final (name, b) in boxes) {
      if (name == 'esds') d = b;
      if (name == 'wave') d = _find(b, 'esds');
      if (d != null) break;
    }
    if (d == null) return null;
    var at = 4;
    int size() {
      var v = 0;
      for (var i = 0; i < 4; i++) {
        final b = d!.getUint8(at++);
        v = v << 7 | b & 127;
        if (b < 128) break;
      }
      return v;
    }

    if (d.getUint8(at++) != 3) return null;
    size();
    final flags = d.getUint8(at + 2);
    at += 3;
    if (flags & 128 != 0) at += 2;
    if (flags & 64 != 0) at += 1 + d.getUint8(at);
    if (flags & 32 != 0) at += 2;
    if (d.getUint8(at++) != 4) return null;
    size();
    final codec = d.getUint8(at);
    // AAC as part of MPEG-4, or one of the three MPEG-2 kinds.
    if (codec != 0x40 && !(codec >= 0x66 && codec <= 0x68)) return null;
    at += 13;
    if (d.getUint8(at++) != 5) return null;
    size();
    var bit = at * 8;
    int bits(int n) {
      var v = 0;
      for (var i = 0; i < n; i++, bit++) {
        v = v << 1 | d!.getUint8(bit >> 3) >> (7 - (bit & 7)) & 1;
      }
      return v;
    }

    var object = bits(5);
    final index = bits(4);
    const rates = [
      96000,
      88200,
      64000,
      48000,
      44100,
      32000,
      24000,
      22050,
      16000,
      12000,
      11025,
      8000,
      7350,
    ];
    if (index >= rates.length) return null;
    final channels = bits(4);
    if (object == 5 || object == 29) {
      // The added high part is found in the frames; the header names the rest.
      if (bits(4) == 15) bits(24);
      object = bits(5);
    }
    // The header only has room for the first four, and 0 channels means that
    // they are described elsewhere.
    if (object < 1 || object > 4 || channels < 1 || channels > 7) return null;
    if (bits(1) == 1) return null; // Short frames, which the header cannot say.
    return (object, index, channels, rates[index], 1024);
  }

  /// Two frames more are in front, since a frame needs the one before it.
  @override
  Future<Start> from(double second, [Stop? stop]) async {
    final first = max(0, _frame(second) - 2);
    return (
      bytes: Rest(this, _starts[first]),
      begins: first * frame / rate - delay,
      unsure: null,
    );
  }

  int _frame(double second) =>
      ((second + delay) * rate / frame).floor().clamp(0, _at.length - 1);

  @override
  Future<Piece?> head(double seconds) => _piece(0, _frame(seconds) + 2);

  @override
  Future<Piece?> tail(double seconds) =>
      _piece(_frame(this.seconds - seconds) - 2, _at.length);

  Future<Piece?> _piece(int first, int end) async {
    final a = max(0, first), b = min(end, _at.length);
    final last = _at[b - 1] + _starts[b] - _starts[b - 1] - 7;
    if (await _file.here(_at[a]) < last - _at[a]) return null;
    return (
      bytes: await read(_starts[a], _starts[b] - _starts[a]),
      begins: a * frame / rate - delay,
      mp3: false,
    );
  }

  int _frameAt(int offset) {
    var lo = 0, hi = _at.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  @override
  Future<Uint8List> read(int offset, int length, [Stop? stop]) async {
    final end = min(offset + length, this.length);
    if (offset < 0 || offset >= end) return Uint8List(0);
    final first = _frameAt(offset), last = _frameAt(end - 1);
    final out = Uint8List(_starts[last + 1] - _starts[first]);
    int size(int i) => _starts[i + 1] - _starts[i] - 7;
    var i = first;
    while (i <= last) {
      // Frames that follow each other are read at once.
      var j = i;
      while (j < last && _at[j + 1] == _at[j] + size(j)) {
        j++;
      }
      final from = _at[i];
      final part = await _file.read(from, _at[j] + size(j) - from, stop);
      for (; i <= j; i++) {
        final to = _starts[i] - _starts[first], n = size(i), all = n + 7;
        out
          ..setRange(to, to + 7, _header)
          ..[to + 3] |= all >> 11
          ..[to + 4] = all >> 3 & 255
          ..[to + 5] |= (all & 7) << 5
          ..setRange(to + 7, to + 7 + n, part, _at[i] - from);
      }
    }
    return Uint8List.sublistView(
      out,
      offset - _starts[first],
      end - _starts[first],
    );
  }
}
