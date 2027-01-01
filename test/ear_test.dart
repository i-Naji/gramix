import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/ear.dart';

class _File implements ByteSource {
  _File(String name) : _bytes = File(name).readAsBytesSync();
  final Uint8List _bytes;

  /// How much of it has arrived.
  late int arrived = _bytes.length;
  int reads = 0;

  @override
  int get length => _bytes.length;
  @override
  Future<int> here(int offset) async => max(0, arrived - offset);
  @override
  Future<Uint8List> read(int offset, int length, [Stop? stop]) async {
    reads++;
    return Uint8List.sublistView(
      _bytes,
      offset,
      min(offset + length, _bytes.length),
    );
  }
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('ear'));
  tearDown(() => folder.deleteSync(recursive: true));

  Ear ear() => Ear(
    folder: () async => Directory('${folder.path}/mixes'),
    weights: () async =>
        ByteData.sublistView(File('assets/beats/beats.bin').readAsBytesSync()),
  );

  test('hears both ends of a song and remembers them', () async {
    for (final name in ['surf.mp3', 'rain.m4a']) {
      final first = ear(), file = _File('assets/$name');
      expect(await first.hear(name, file, first: true), isTrue);
      expect(await first.hear(name, file, first: false), isTrue);
      final notes = first[name]!;
      expect(notes.start!.from, 0);
      expect(notes.end!.from, greaterThanOrEqualTo(0));
      expect(notes.loudness, inInclusiveRange(-60, 0));
      final known = first.version;
      expect(await first.hear(name, file, first: false), isFalse);
      expect(first.version, known);

      final later = ear(), again = _File('assets/$name');
      expect(await later.hear(name, again, first: true), isTrue);
      expect(later[name]!.end!.toJson(), notes.end!.toJson());
      expect(again.reads, 0);
    }
  });

  test('waits for the parts it needs', () async {
    final e = ear(), file = _File('assets/surf.mp3');
    file.arrived = file.length ~/ 4;
    expect(await e.hear('a', file, first: true), isFalse);
    file.arrived = file.length * 3 ~/ 4;
    expect(await e.hear('a', file, first: true), isTrue);
    expect(await e.hear('a', file, first: false), isFalse);
    file.arrived = file.length;
    expect(await e.hear('a', file, first: false), isTrue);
  });

  test('goes on with another reader of the song', () async {
    final e = ear(), file = _File('assets/surf.mp3');
    file.arrived = file.length * 3 ~/ 4;
    expect(await e.hear('a', file, first: true), isTrue);
    expect(await e.hear('a', file, first: false), isFalse);
    file.arrived = 0;
    final again = _File('assets/surf.mp3');
    expect(await e.hear('a', again, first: false), isTrue);
  });

  test('keeps nothing of an account that left meanwhile', () async {
    final e = ear(), file = _File('assets/surf.mp3');
    final heard = e.hear('a', file, first: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    e.forget();
    expect(await heard, isFalse);
    expect(e['a'], isNull);
    expect(Directory('${folder.path}/mixes').existsSync(), isFalse);
    expect(await e.hear('a', file, first: true), isTrue);
  });

  test('gives up on a file that is no song, and on broken notes', () async {
    final e = ear(), file = _File('pubspec.yaml');
    expect(await e.hear('a', file, first: true), isFalse);
    final reads = file.reads;
    expect(await e.hear('a', file, first: true), isFalse);
    expect(await e.hear('a', file, first: true), isFalse);
    expect(file.reads, lessThan(reads * 2 + 1));
    expect(e['a']!.loudness, isNull);

    Directory('${folder.path}/mixes').createSync();
    File('${folder.path}/mixes/b.json').writeAsStringSync('{"version":1,"st');
    expect(await e.hear('b', _File('assets/surf.mp3'), first: true), isTrue);
  });
}
