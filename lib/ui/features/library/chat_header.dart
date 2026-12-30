import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/library/song_actions.dart';

/// The big picture of a chat, which shrinks to a bar while you scroll.
class ChatHeader extends StatelessWidget {
  const ChatHeader(
    this.chat, {
    super.key,
    required this.title,
    required this.detail,
    this.actions = const [],
    this.small = false,
  });
  final Chat chat;
  final String title, detail;

  final List<Widget> actions;

  /// Only the bar, to leave room for a search.
  final bool small;

  /// How far it shrinks while you scroll.
  static double folds(BuildContext context) => _tall(context) - kToolbarHeight;

  static double _tall(BuildContext context) => context.fit(280, 200);

  @override
  Widget build(BuildContext context) => SliverAppBar(
    pinned: true,
    expandedHeight: small ? kToolbarHeight : _tall(context),
    systemOverlayStyle: SystemUiOverlayStyle.light,
    leadingWidth: 68,
    leading: Navigator.canPop(context)
        ? OnPicture(
            tooltip: 'Back',
            onPressed: () => Navigator.maybePop(context),
            icon: Icons.arrow_back_rounded,
          )
        : null,
    actions: [
      for (final action in actions)
        Padding(padding: const EdgeInsets.only(right: 8), child: action),
    ],
    flexibleSpace: LayoutBuilder(
      builder: (context, size) {
        final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
        final room = size.maxHeight - top;
        final open = (room / folds(context)).clamp(0.0, 1.0);
        final name = 20 + context.fit(12, 8) * open;
        final letters = MediaQuery.textScalerOf(context);
        // Large letters would push the title up between the buttons.
        final both =
            (letters.scale(name) + letters.scale(15)) * 1.35 + 16 <= room;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: ChatArt(chat, size: size.maxWidth, radius: 0),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x4d000000), Color(0xcc000000)],
                ),
              ),
            ),
            Positioned(
              left: 16 + 52 * (1 - open),
              right: 16 + 56 * actions.length * (1 - open),
              bottom: 12 + 4 * open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Line(
                    title,
                    size: name,
                    weight: heavy,
                    color: Colors.white,
                    moves: true,
                  ),
                  if (open > .6 && both)
                    Row(
                      children: [
                        Icon(
                          kindIcon(chat.kind),
                          size: 19,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Line(detail, size: 15, color: Colors.white),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class OnPicture extends StatelessWidget {
  const OnPicture({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: PictureGlass(
      child: IconButton(
        tooltip: tooltip,
        color: Colors.white,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    ),
  );
}

class PlayButtons extends StatelessWidget {
  const PlayButtons({super.key, required this.onPlay, required this.onShuffle});
  final VoidCallback onPlay, onShuffle;

  static Size _room(BuildContext context) => Size(0, context.fit(54, 48));

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: _room(context)),
          onPressed: onPlay,
          icon: const Icon(Icons.play_arrow_rounded, size: 28),
          label: const Text('Play'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: _room(context),
            backgroundColor: context.look.fill.withValues(alpha: .16),
            foregroundColor: context.look.accent,
          ),
          onPressed: onShuffle,
          icon: const Icon(Icons.shuffle_rounded, size: 24),
          label: const Text('Shuffle'),
        ),
      ),
    ],
  );
}
