import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/embedded_cover.dart';

List<int> _be(int value) => [
  value >> 24 & 255,
  value >> 16 & 255,
  value >> 8 & 255,
  value & 255,
];
List<int> _safe(int value) => [
  value >> 21 & 127,
  value >> 14 & 127,
  value >> 7 & 127,
  value & 127,
];
List<int> _box(String name, List<int> body) => [
  ..._be(body.length + 8),
  ...ascii.encode(name),
  ...body,
];

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('gramix-cover-'));
  tearDown(() => folder.deleteSync(recursive: true));

  Uint8List? find(List<int> bytes) {
    final file = File('${folder.path}/song')..writeAsBytesSync(bytes);
    return coverInside(file.path);
  }

  const picture = [255, 216, 255, 224, 1, 2, 3];

  List<int> apic(int type, List<int> data, {int text = 0}) => [
    text,
    ...ascii.encode('image/jpeg'),
    0,
    type,
    if (text == 1) ...[255, 254, 65, 0, 0, 0] else 0,
    ...data,
  ];

  List<int> id3(List<List<int>> pictures, {int version = 3, int flags = 0}) {
    final frames = [
      ...ascii.encode('TIT2'),
      ...version == 4 ? _safe(3) : _be(3),
      0, 0, 0, 65, 66, //
      for (final body in pictures) ...[
        ...ascii.encode('APIC'),
        ...version == 4 ? _safe(body.length) : _be(body.length),
        0,
        0,
        ...body,
      ],
      ...List.filled(20, 0),
    ];
    return [
      ...ascii.encode('ID3'),
      version,
      0,
      flags,
      ..._safe(frames.length),
      ...frames,
      ...List.filled(50, 7),
    ];
  }

  test('finds the front cover of an mp3', () {
    for (final version in [3, 4]) {
      final song = id3([
        apic(4, [9, 9]),
        apic(3, picture, text: 1),
      ], version: version);
      expect(find(song), picture, reason: 'version $version');
    }
    expect(find(id3([apic(0, picture)])), picture);
  });

  test('undoes the padding older taggers put in', () {
    final plain = id3([
      apic(3, [255, 0, 216, 255, 224]),
    ], flags: 128);
    final tag = [
      for (final byte in plain.skip(10).take(plain.length - 60)) ...[
        byte,
        if (byte == 255) 0,
      ],
    ];
    final song = [...plain.take(6), ..._safe(tag.length), ...tag];
    expect(find(song), [255, 0, 216, 255, 224]);
  });

  test('finds the cover of an m4a', () {
    final cover = _box(
      'covr',
      _box('data', [0, 0, 0, 13, 0, 0, 0, 0, ...picture]),
    );
    final song = [
      ..._box('ftyp', ascii.encode('M4A ')),
      ..._box('mdat', List.filled(300, 1)),
      ..._box('moov', [
        ..._box('mvhd', List.filled(12, 0)),
        ..._box(
          'udta',
          _box('meta', [
            0,
            0,
            0,
            0,
            ..._box('hdlr', [1]),
            ..._box('ilst', cover),
          ]),
        ),
      ]),
    ];
    expect(find(song), picture);
  });

  test('finds the cover of a flac', () {
    final block = [
      ..._be(3), ..._be(10), ...ascii.encode('image/jpeg'), ..._be(0), //
      ..._be(1), ..._be(1), ..._be(24), ..._be(0),
      ..._be(picture.length), ...picture,
    ];
    final song = [
      ...ascii.encode('fLaC'),
      0, 0, 0, 2, 5, 5, //
      134, 0, 0, block.length, ...block,
    ];
    expect(find(song), picture);
  });

  test('files made to waste time are given up', () {
    final flac = [
      ...ascii.encode('fLaC'),
      for (var i = 0; i < 200000; i++) ...[1, 0, 0, 0],
    ];
    final mp4 = [
      ..._box('ftyp', const []),
      for (var i = 0; i < 200000; i++) ..._box('free', const []),
    ];
    for (final song in [flac, mp4]) {
      final time = Stopwatch()..start();
      expect(find(song), isNull);
      expect(time.elapsedMilliseconds, lessThan(100));
    }
  });

  test('songs without a cover, and broken ones, have none', () {
    expect(find([]), isNull);
    expect(find(List.filled(500, 3)), isNull);
    expect(find(id3([])), isNull);
    final whole = id3([apic(3, picture)]);
    for (var cut = 0; cut < whole.length - 60; cut += 3) {
      find(whole.sublist(0, cut));
    }
    expect(find([...ascii.encode('ID3'), 3, 0, 0, 127, 127, 127, 127]), isNull);
    expect(find([..._be(1 << 30), ...ascii.encode('moov'), 1]), isNull);
  });
}
