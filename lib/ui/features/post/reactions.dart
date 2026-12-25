import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/feed.dart';

/// Views and reactions of a post. A tap on a reaction adds yours.
class Reactions extends ConsumerStatefulWidget {
  const Reactions(this.song, this.post, {super.key});
  final Song song;
  final Post post;
  @override
  ConsumerState<Reactions> createState() => _ReactionsState();
}

class _ReactionsState extends ConsumerState<Reactions> {
  bool _busy = false;

  Future<void> _react(String emoji, bool on) async {
    final ask = ref.read(askProvider);
    if (ask == null || _busy) return;
    setState(() => _busy = true);
    try {
      await react(ask, widget.song, emoji, on);
      if (!mounted) return;
      ref.invalidate(postProvider(widget.song));
      await ref.read(postProvider(widget.song).future);
    } catch (error) {
      if (mounted) say(context, why(error), wrong: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pick() async {
    final emoji = await showSheet<String>(
      context,
      tall: false,
      builder: (_) => _Choices(widget.song),
    );
    if (emoji == null || !mounted) return;
    final mine = widget.post.reactions.any((r) => r.mine && r.emoji == emoji);
    if (!mine) await _react(emoji, true);
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look, post = widget.post;
    final online = ref.watch(askProvider) != null;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (post.views > 0)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              label: '${post.views} views',
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.visibility_outlined, size: 18, color: look.muted),
                  const SizedBox(width: 5),
                  Line(shortCount(post.views), size: 14),
                ],
              ),
            ),
          ),
        for (final r in post.reactions)
          _Chip(
            '${r.emoji} ${shortCount(r.count)}',
            on: r.mine,
            // Others are pictures or cost Stars.
            onTap: r.plain && online && !_busy
                ? () => _react(r.emoji, !r.mine)
                : null,
          ),
        if (online)
          IconButton(
            tooltip: 'Add a reaction',
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.add_reaction_outlined, size: 23),
          ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Semantics(
      button: onTap != null,
      selected: on,
      child: Press(
        radius: 24,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: on ? look.accent.withValues(alpha: .18) : look.panel,
                border: Border.all(color: on ? look.accent : look.line),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                child: Text(
                  text,
                  style: TextStyle(color: on ? look.accent : null),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _choicesProvider = FutureProvider.autoDispose
    .family<ReactionChoices, Song>((ref, song) async {
      final ask = ref.watch(askProvider);
      if (ask == null) throw const NoConnection('You are not connected.');
      return reactionChoices(ask, song);
    }, retry: (_, _) => null);

class _Choices extends ConsumerWidget {
  const _Choices(this.song);
  final Song song;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(_choicesProvider(song));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: switch (choices) {
          AsyncData(value: (:final emoji, :final tags, :final problem)) =>
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading(tags ? 'Tag this song' : 'React to this post'),
                if (problem != null) Hint(problem),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      children: [
                        for (final each in emoji)
                          Press(
                            onTap: () => Navigator.pop(context, each),
                            radius: 26,
                            child: SizedBox.square(
                              dimension: 52,
                              child: Center(
                                child: Text(
                                  each,
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(fontSize: 28),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          AsyncError(:final error) => Hint(why(error)),
          _ => const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
        },
      ),
    );
  }
}
