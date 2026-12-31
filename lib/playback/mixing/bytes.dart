import 'dart:typed_data';

/// Tells a read that nobody waits for it any more.
class Stop {
  Stop([this._over]);
  final Stop? _over;
  bool _on = false;

  bool get on => _on || (_over?.on ?? false);
  set on(bool value) => _on = value;
}

class Stopped implements Exception {
  const Stopped();
}

/// A song of which any part can be read. A read waits until all of the part
/// is there.
abstract interface class ByteSource {
  int get length;

  /// How much has arrived from [offset] on without a gap.
  Future<int> here(int offset);
  Future<Uint8List> read(int offset, int length, [Stop? stop]);
}

/// The part of a file from [_from] on.
class Rest implements ByteSource {
  Rest(this._all, this._from);
  final ByteSource _all;
  final int _from;
  @override
  int get length => _all.length - _from;
  @override
  Future<int> here(int offset) => _all.here(_from + offset);
  @override
  Future<Uint8List> read(int offset, int length, [Stop? stop]) =>
      _all.read(_from + offset, length, stop);
}

/// Where to start a decoder to hear a song from a given second.
typedef Start = ({
  ByteSource bytes,

  /// The second of the song that the first decoded sample belongs to.
  double begins,

  /// Set if [begins] is a guess: the byte of the file that settles it later.
  int? unsure,
});

/// The frames of a song.
abstract interface class Frames {
  /// The length of the song, as far as it is known.
  double get seconds;
  Future<Start> from(double second, [Stop? stop]);

  /// The second that a decoder started at this byte begins with, once the
  /// file has arrived that far.
  double? settle(int byte);

  /// Learns from what has arrived since.
  Future<void> grow();
}
