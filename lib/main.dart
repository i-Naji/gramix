import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/platform/phone.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/app.dart';

Future<Playback> initializePlayback() async {
  WidgetsFlutterBinding.ensureInitialized();
  final audio = await AudioService.init(
    builder: Playback.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'sh.naji.gramix.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
      androidNotificationIcon: 'drawable/ic_notification',
    ),
  );
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  session.becomingNoisyEventStream.listen((_) => audio.quiet());
  session.interruptionEventStream.listen((event) {
    // For a short sound, others only play softer.
    if (event.begin && event.type != AudioInterruptionType.duck) audio.quiet();
  });
  return audio;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (audio, missing) = await (initializePlayback(), missingLetters()).wait;
  cantDraw(missing);
  final app = ProviderContainer(
    overrides: [playbackProvider.overrideWithValue(audio)],
  );
  await app.read(settingsProvider.notifier).loaded;
  app.listen(mixesProvider, (_, on) => audio.mixes = on, fireImmediately: true);
  runApp(UncontrolledProviderScope(container: app, child: const Gramix()));
}
