import 'package:flutter/services.dart';

import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/range_server.dart';
import 'package:gramix/data/telegram/telegram.dart';

enum Sample {
  surf('Surf', 'mp3', 'audio/mpeg', 90),
  rain('Rain', 'm4a', 'audio/mp4', 60);

  const Sample(this.title, this.extension, this.mime, this.seconds);
  final String title, extension, mime;
  final int seconds;

  Song get song => Song(
    messageId: -1 - index,
    size: 0,
    duration: seconds,
    title: title,
    artist: 'Offline test',
    mime: mime,
  );

  Playable get playable => (song: song, open: load, cover: null);

  Future<SampleBytes> load() async {
    final data = await rootBundle.load('assets/$name.$extension');
    return SampleBytes(this, Uint8List.sublistView(data));
  }
}

class SampleBytes implements SongBytes {
  SampleBytes(this.sample, this.bytes);

  final Sample sample;
  final Uint8List bytes;
  bool _closed = false;
  int served = 0;

  @override
  int get length => bytes.length;
  @override
  String get mime => sample.mime;

  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    // Slow enough to try a seek during the load.
    await Future<void>.delayed(Duration(milliseconds: (end - start) ~/ 200));
    if (_closed || !current()) throw const Problem('Stopped');
    served += end - start;
    return Uint8List.sublistView(bytes, start, end);
  }

  @override
  Future<void> cancel() async => _closed = true;
}
