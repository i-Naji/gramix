import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/features/library/feed.dart';

String speedLabel(double speed) =>
    '${speed.toString().replaceFirst(RegExp(r'\.0$'), '')}×';

/// Shows the speed and opens the sheet to change it.
class SpeedButton extends StatelessWidget {
  const SpeedButton(this.audio, {super.key});
  final Playback audio;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: audio.speed,
    builder: (context, speed, _) {
      final look = context.look;
      return Semantics(
        button: true,
        label: 'Speed',
        child: Press(
          radius: 24,
          onTap: () =>
              showSheet<void>(context, builder: (_) => SpeedSheet(audio)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Container(
              constraints: const BoxConstraints(minWidth: 52, minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: look.muted.withValues(alpha: .35)),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  speedLabel(speed),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: speed == 1 ? look.text : look.accent,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class SpeedSheet extends ConsumerStatefulWidget {
  const SpeedSheet(this.audio, {super.key});
  final Playback audio;
  @override
  ConsumerState<SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends ConsumerState<SpeedSheet> {
  static const _least = .5, _most = 2.5, _step = .05;

  late double _before;

  /// While dragging. The speed is set when the finger lets go.
  double? _drag;

  int? _chat;

  Playback get audio => widget.audio;

  @override
  void initState() {
    super.initState();
    _chat = _now;
    _before = audio.usualSpeed;
    audio.playQueue.addListener(_watch);
  }

  @override
  void dispose() {
    audio.playQueue.removeListener(_watch);
    super.dispose();
  }

  int? get _now => audio.playQueue.value.current?.item.song.chatId;

  void _watch() {
    if (_now == _chat) return;
    setState(() {
      _chat = _now;
      _before = audio.usualSpeed;
      _drag = null;
    });
  }

  /// Removes the rounding error of adding .05.
  double _round(double speed) =>
      ((speed / _step).round() * _step * 100).round() / 100;

  void _set(double speed) {
    final to = _round(speed.clamp(_least, _most));
    final chat = _chat;
    if (chat != null && savedSpeed(ref.read(settingsProvider), chat) != null) {
      unawaited(ref.read(settingsProvider.notifier).set(speedKey(chat), to));
    }
    setState(() => _drag = null);
    unawaited(audio.setSpeed(to));
  }

  void _keep(int chat, bool on) {
    final settings = ref.read(settingsProvider.notifier);
    final speed = audio.speed.value;
    unawaited(settings.set(speedKey(chat), on ? speed : null));
    if (on) {
      audio.usualSpeed = _before;
    } else {
      unawaited(audio.setSpeed(speed));
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: StreamBuilder<MediaItem?>(
        stream: audio.mediaItem,
        initialData: audio.mediaItem.value,
        builder: (context, item) => ValueListenableBuilder(
          valueListenable: audio.speed,
          builder: (context, speed, _) =>
              _page(context, _drag ?? speed, item.data?.duration),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context, double speed, Duration? length) {
    final look = context.look;
    final song = audio.playQueue.value.current?.item.song;
    final chat = song == null ? null : ref.watch(chatProvider(song.chatId));
    final seconds = length?.inSeconds ?? 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Speed',
                style: TextStyle(fontSize: 20, fontWeight: heavy),
              ),
            ),
            Text(
              speedLabel(speed),
              style: TextStyle(
                fontSize: 30,
                fontWeight: heavy,
                color: look.accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Slower',
              onPressed: speed > _least ? () => _set(speed - _step) : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            Expanded(
              child: Slider(
                key: ValueKey(_chat),
                min: _least,
                max: _most,
                divisions: 40,
                value: speed.clamp(_least, _most),
                semanticFormatterCallback: (to) => speedLabel(_round(to)),
                onChanged: (to) => setState(() => _drag = _round(to)),
                onChangeEnd: _set,
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Faster',
              onPressed: speed < _most ? () => _set(speed + _step) : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 8,
          children: [
            for (final each in const [.8, 1.0, 1.25, 1.5, 2.0])
              Expanded(
                child: _Choice(
                  each == 1 ? 'Normal' : speedLabel(each),
                  on: each == speed,
                  onTap: () => _set(each),
                ),
              ),
          ],
        ),
        if (seconds > 0)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              speed == 1
                  ? 'The song takes ${clock(seconds)}.'
                  : 'The song takes ${clock((seconds / speed).round())} '
                        'instead of ${clock(seconds)}.',
              style: TextStyle(fontSize: 14, color: look.muted),
            ),
          ),
        if (chat != null) ...[
          const SizedBox(height: 12),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remember for this chat'),
            subtitle: Text('Songs from ${chat.title} start at this speed.'),
            value: ref.watch(
              settingsProvider.select((s) => savedSpeed(s, chat.id) != null),
            ),
            onChanged: (on) => _keep(chat.id, on),
          ),
        ],
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.label, {required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on ? context.look.fill : context.look.line,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Press(
        radius: 24,
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: on ? Colors.white : context.look.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
