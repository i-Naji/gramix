import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the sound filter of the mixer, and what listens to songs for it.
void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: 'deck',
      assetName: 'playback/mixing/deck_bus.dart',
      sources: ['hook/deck.c'],
      flags: ['-O3', '-ffast-math', '-fvisibility=hidden'],
      libraries: [
        if (input.config.code.targetOS case OS.android || OS.linux) 'm',
      ],
    ).run(input: input, output: output);
    final target = input.config.code.targetOS;
    await CBuilder.library(
      name: 'beats',
      assetName: 'playback/mixing/sound.dart',
      sources: ['hook/beats.c', 'hook/decode.c'],
      flags: [
        '-O3',
        '-ffast-math',
        '-fvisibility=hidden',
        if (target case OS.iOS || OS.macOS) ...[
          '-framework',
          'AudioToolbox',
          '-framework',
          'CoreFoundation',
        ],
      ],
      libraries: [
        if (target case OS.android || OS.linux) 'm',
        if (target == OS.android) 'mediandk',
      ],
    ).run(input: input, output: output);
  });
}
