import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/samples.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/player/player_frame.dart';

/// The player with two sounds from the app, without Telegram.
class PreviewPage extends ConsumerStatefulWidget {
  const PreviewPage({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  ConsumerState<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends ConsumerState<PreviewPage> {
  final _player = GlobalKey<PlayerFrameState>();

  Future<void> _close() async {
    await ref.read(playbackProvider).stop();
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(playbackProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        final player = _player.currentState;
        player != null && player.isOpen ? player.close() : _close();
      },
      child: PlayerFrame(
        key: _player,
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            children: [
              TabTitle(
                'Player preview',
                action: IconButton(
                  tooltip: 'Exit preview',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _close,
                ),
              ),
              const Hint(
                'Play a sound that comes with the app, then open the player to seek. No Telegram connection is used.',
              ),
              RowGroup(
                children: [
                  for (final sample in Sample.values)
                    ListTile(
                      leading: Icon(
                        sample == Sample.surf
                            ? Icons.waves_rounded
                            : Icons.grain_rounded,
                        size: 30,
                        color: context.look.accent,
                      ),
                      title: Line.title(sample.title, size: 16),
                      subtitle: Line(clock(sample.seconds)),
                      trailing: Icon(
                        Icons.play_circle_fill_rounded,
                        color: context.look.accent,
                        size: 36,
                      ),
                      onTap: () => audio.playAll([
                        for (final s in Sample.values) s.playable,
                      ], start: sample.index),
                    ),
                ],
              ),
              const EndRoom(),
            ],
          ),
        ),
      ),
    );
  }
}
