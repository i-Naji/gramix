import 'dart:io';
import 'dart:typed_data';

const _most = 8 * 1024 * 1024;

const _parts = 2000;

/// The cover inside a song file, or null. Reads the disk synchronously.
Uint8List? coverInside(String path) {
  RandomAccessFile? file;
  try {
    file = File(path).openSync();
    final head = file.readSync(10);
    if (head.length < 10) return null;
    if (_name(head, 0, 3) == 'ID3') return _id3(file, head);
    if (_name(head, 0, 4) == 'fLaC') return _flac(file);
    if (_name(head, 4, 4) == 'ftyp') {
      return _mp4(file, 0, file.lengthSync(), 0);
    }
    return null;
  } on FileSystemException {
    return null;
  } on RangeError {
    // The file is shorter than its tags say.
    return null;
  } finally {
    file?.closeSync();
  }
}

String _name(Uint8List bytes, int at, int length) =>
    String.fromCharCodes(bytes, at, at + length);

int _number(Uint8List bytes, int at, [int length = 4]) {
  var value = 0;
  for (var i = 0; i < length; i++) {
    value = value << 8 | bytes[at + i];
  }
  return value;
}

/// Tag sizes use seven bits of each byte.
int _size(Uint8List bytes, int at) =>
    bytes[at] << 21 | bytes[at + 1] << 14 | bytes[at + 2] << 7 | bytes[at + 3];

Uint8List? _id3(RandomAccessFile file, Uint8List head) {
  final version = head[3], flags = head[5];
  final length = _size(head, 6);
  if (version < 2 || version > 4 || length > 2 * _most) return null;
  var tag = file.readSync(length);
  final padded = flags & 0x80 != 0;
  if (padded && version < 4) tag = _unpad(tag);
  var at = 0;
  if (flags & 0x40 != 0 && version > 2) {
    at = version == 3 ? _number(tag, 0) + 4 : _size(tag, 0);
  }
  final small = version == 2, header = small ? 6 : 10;
  Uint8List? other;
  while (at + header <= tag.length && tag[at] != 0) {
    final name = _name(tag, at, small ? 3 : 4);
    final size = switch (version) {
      2 => _number(tag, at + 3, 3),
      3 => _number(tag, at + 4),
      _ => _size(tag, at + 4),
    };
    final options = small ? 0 : tag[at + 9];
    at += header;
    if (size <= 0 || at + size > tag.length) break;
    if (name == 'APIC' || name == 'PIC') {
      var body = Uint8List.sublistView(tag, at, at + size);
      final packed = options & (version == 4 ? 0x0c : 0xc0) != 0;
      if (version == 4) {
        if (options & 1 != 0) body = Uint8List.sublistView(body, 4);
        if (padded || options & 2 != 0) body = _unpad(body);
      }
      if (!packed) {
        final (type, picture) = _picture(body, small);
        if (type == 3 && picture != null) return picture;
        other ??= picture;
      }
    }
    at += size;
  }
  return other;
}

(int, Uint8List?) _picture(Uint8List body, bool small) {
  final wide = body[0] == 1 || body[0] == 2;
  // v2.2 has three letters, later versions a zero-terminated text.
  var at = small ? 4 : body.indexOf(0, 1) + 1;
  if (at == 0) return (0, null);
  final type = body[at++];
  final step = wide ? 2 : 1;
  while (body[at] != 0 || (wide && body[at + 1] != 0)) {
    at += step;
  }
  at += step;
  return (type, _copy(body, at, body.length));
}

/// Removes the zero after every 255.
Uint8List _unpad(Uint8List bytes) {
  final out = Uint8List(bytes.length);
  var length = 0;
  for (var i = 0; i < bytes.length; i++) {
    out[length++] = bytes[i];
    if (bytes[i] == 255 && i + 1 < bytes.length && bytes[i + 1] == 0) i++;
  }
  return Uint8List.sublistView(out, 0, length);
}

Uint8List? _flac(RandomAccessFile file) {
  file.setPositionSync(4);
  for (var part = 0; part < _parts; part++) {
    final head = file.readSync(4);
    if (head.length < 4) return null;
    final length = _number(head, 1, 3);
    if (head[0] & 127 != 6) {
      if (head[0] & 128 != 0) return null;
      file.setPositionSync(file.positionSync() + length);
      continue;
    }
    if (length > _most) return null;
    final body = file.readSync(length);
    var at = 4;
    // Two texts, then four numbers.
    at += 4 + _number(body, at);
    at += 4 + _number(body, at);
    at += 16;
    return _copy(body, at + 4, at + 4 + _number(body, at));
  }
  return null;
}

const _path = ['moov', 'udta', 'meta', 'ilst', 'covr', 'data'];

/// Follows [_path] through the boxes between [at] and [end].
Uint8List? _mp4(RandomAccessFile file, int at, int end, int depth) {
  for (var part = 0; part < _parts && at + 8 <= end; part++) {
    file.setPositionSync(at);
    final head = file.readSync(16);
    if (head.length < 8) return null;
    var size = _number(head, 0), start = at + 8;
    if (size == 1) {
      if (head.length < 16) return null;
      size = _number(head, 8, 8);
      start = at + 16;
    } else if (size == 0) {
      size = end - at;
    }
    final stop = at + size;
    if (stop < start || stop > end) return null;
    if (_name(head, 4, 4) == _path[depth]) {
      if (depth == _path.length - 1) {
        final length = stop - start - 8;
        if (length <= 0 || length > _most) return null;
        file.setPositionSync(start + 8);
        return file.readSync(length);
      }
      // This box has a version number first.
      if (_path[depth] == 'meta') start += 4;
      return _mp4(file, start, stop, depth + 1);
    }
    at = stop;
  }
  return null;
}

Uint8List? _copy(Uint8List bytes, int from, int to) =>
    to <= from || to - from > _most ? null : bytes.sublist(from, to);
