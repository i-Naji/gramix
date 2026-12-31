import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/song_stream.dart';

/// The mixer can't play this song. Another player may.
class Unmixable implements Exception {
  const Unmixable();
}

/// A song that is ready to play from some second on.
abstract interface class Track {
  AudioSource get source;

  /// The length of the song. A guess in some MP3s until all of it is here.
  double get seconds;

  /// The second of the song that the sound starts with.
  double get begins;

  /// False while [begins] is a guess.
  bool get exact;

  /// The song can be played up to here without waiting for the network.
  double get covered;

  /// [begins] was corrected by some seconds.
  set onMoved(void Function(double by)? f);

  /// The sound pauses for more data, or goes on.
  set onWaiting(void Function(bool on)? f);

  /// The same song from another second. Null if this track can seek itself.
  Future<Track?>? at(double second, Stop stop);

  Future<void> close();
}

/// A song that is here as a whole.
class FileTrack implements Track {
  FileTrack._(this.source)
    : seconds = SoLoud.instance.getLength(source).inMicroseconds / 1e6;

  static Future<FileTrack> open(String path) async {
    try {
      final source = await SoLoud.instance.loadFile(path, mode: LoadMode.disk);
      final track = FileTrack._(source);
      if (track.seconds > 0) return track;
      await track.close();
    } on SoLoudException {
      // Reported below.
    }
    throw const Unmixable();
  }

  @override
  final AudioSource source;
  @override
  final double seconds;
  @override
  double get begins => 0;
  @override
  bool get exact => true;
  @override
  double get covered => double.infinity;
  @override
  set onMoved(void Function(double by)? f) {}
  @override
  set onWaiting(void Function(bool on)? f) {}
  @override
  Future<Track?>? at(double second, Stop stop) => null;
  @override
  Future<void> close() => SoLoud.instance.disposeSource(source);
}

/// A song that still arrives.
class StreamTrack implements Track {
  StreamTrack._(this._song, this._part) {
    _song.users++;
  }

  /// Null if it was stopped.
  static Future<StreamTrack?> open(
    ByteSource file,
    double second,
    Stop stop,
  ) async {
    SongStream? song;
    try {
      song = await SongStream.open(file, stop);
      if (song == null) throw const Unmixable();
      final part = await song.prepare(second, stop);
      if (part != null) return StreamTrack._(song, part);
    } on Stopped {
      return null;
    } on FormatException {
      throw const Unmixable();
    } finally {
      if (song?.users == 0) await song!.close();
    }
    return null;
  }

  final SongStream _song;
  final SongPart _part;

  @override
  AudioSource get source => _part.source;
  @override
  double get seconds {
    final known = _song.seconds, ends = _part.ends;
    // A jump may leave a gap, and then the length stays a guess.
    return ends != null && (ends - known).abs() > 1 ? ends : known;
  }

  @override
  double get begins => _part.begins;
  @override
  bool get exact => _part.unsure == null;
  @override
  double get covered => _part.covered;
  @override
  set onMoved(void Function(double by)? f) => _part.onMoved = f;
  @override
  set onWaiting(void Function(bool on)? f) => _part.onWaiting = f;

  @override
  Future<Track?>? at(double second, Stop stop) async {
    final part = await _song.prepare(second, stop);
    return part == null ? null : StreamTrack._(_song, part);
  }

  bool _closed = false;
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _part.close();
    if (--_song.users == 0) await _song.close();
  }
}
