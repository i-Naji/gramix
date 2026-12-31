import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gramix/playback/remote_bytes.dart';

/// A song that is on the phone already.
class SavedBytes implements RemoteBytes {
  SavedBytes(this.file, {required this.length, required this.mime});
  final File file;
  @override
  final int length;
  @override
  final String mime;

  @override
  final ValueListenable<double> loaded = ValueNotifier(1);
  @override
  bool get complete => true;
  @override
  bool get stalled => false;
  @override
  set priority(int value) {}
  @override
  Future<String?> completePath() async => file.path;
  @override
  Future<int> here(int start) async => length - start;
  @override
  Future<void> prefetch({int bytes = 0}) async {}
  @override
  Future<void> cancel() async {}

  @override
  Future<Uint8List> read(
    int start,
    int end,
    bool Function() current, {
    bool Function()? newest,
  }) async {
    final open = await file.open();
    try {
      await open.setPosition(start);
      return await open.read(end - start);
    } finally {
      await open.close();
    }
  }
}
