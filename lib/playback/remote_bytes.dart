import 'package:flutter/foundation.dart';
import 'package:gramix/playback/range_server.dart';

/// Bytes that have to be downloaded first.
abstract interface class RemoteBytes implements SongBytes {
  ValueListenable<double> get loaded;

  /// Whether all of it is on the phone. [loaded] can be 1 before that.
  bool get complete;

  bool get stalled;

  /// How many bytes are on the phone from [start] on, without a gap.
  Future<int> here(int start);

  /// 32 for the current song, less for the next one.
  set priority(int value);

  /// The file on disk, if all of it is there.
  Future<String?> completePath();

  /// Loads the start, before anyone reads it. Can be asked again for more.
  Future<void> prefetch({int bytes});
}
