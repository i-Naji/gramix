import 'package:flutter/foundation.dart';
import 'package:gramix/playback/range_server.dart';

/// Bytes that have to be downloaded first.
abstract interface class RemoteBytes implements SongBytes {
  ValueListenable<double> get loaded;

  bool get stalled;

  /// 32 for the current song, less for the next one.
  set priority(int value);

  /// The file on disk, if all of it is there.
  Future<String?> completePath();

  Future<void> prefetch({int bytes});
}
