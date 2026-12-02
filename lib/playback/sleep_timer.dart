import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/playback/playback.dart';

/// Pauses the music at a time, or null when it is off.
class SleepTimer extends ValueNotifier<DateTime?> {
  SleepTimer(this.pause) : super(null);
  final Future<void> Function() pause;
  Timer? _timer;

  void start(Duration time) {
    _timer?.cancel();
    value = DateTime.now().add(time);
    _timer = Timer(time, () {
      value = null;
      unawaited(pause());
    });
  }

  void cancel() {
    _timer?.cancel();
    value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final sleepTimerProvider = Provider<SleepTimer>((ref) {
  final timer = SleepTimer(ref.watch(playbackProvider).pause);
  ref.onDispose(timer.dispose);
  return timer;
});
