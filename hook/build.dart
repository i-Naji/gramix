import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the sound filter of the mixer.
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
  });
}
