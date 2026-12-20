import 'dart:async';

import 'package:gramix/ui/core/fit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/library/feed.dart';

/// Fills a tab as long as it has no songs.
class FirstSearch extends ConsumerWidget {
  const FirstSearch({super.key, required this.none, this.round = false});
  final Empty none;

  final bool round;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(sessionProvider.select((s) => s.library));
    final opening = ref.watch(chatsProvider).value == null;
    if (sync == null) {
      return SliverToBoxAdapter(child: EmptyLines(round: round));
    }
    return ValueListenableBuilder(
      valueListenable: sync.status,
      builder: (context, index, _) => switch (index.stage) {
        final stage when opening && stage != IndexStage.damaged =>
          SliverToBoxAdapter(child: EmptyLines(round: round)),
        IndexStage.done => EmptySliver(none),
        // Home says what to do about it.
        IndexStage.damaged => SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(child: Hint(searchNote(context, index)!)),
        ),
        IndexStage.failed => EmptySliver(
          Empty(
            Icons.sync_problem_rounded,
            'The search stopped',
            'Telegram did not answer. Your songs show up here once it goes on.',
            action: (label: 'Try again', onTap: (_) => sync.look()),
          ),
        ),
        final stage => SliverToBoxAdapter(
          child: EmptyLines(
            round: round,
            moving: stage == IndexStage.running || stage == IndexStage.checking,
            title: stage == IndexStage.idle
                ? 'Waiting for a connection'
                : 'Looking for music',
            text: switch (stage) {
              IndexStage.idle =>
                'Once you are online, Gramix looks for songs in your chats.',
              IndexStage.running || IndexStage.checking =>
                'Gramix goes through your chats. The first songs show up in a '
                    'moment.',
              _ => '${searchNote(context, index)!}.',
            },
          ),
        ),
      },
    );
  }
}

/// Placeholder rows, shown after a moment.
class EmptyLines extends StatefulWidget {
  const EmptyLines({
    super.key,
    this.title,
    this.text,
    this.round = false,
    this.moving = false,
    this.rows = 6,
  });
  final String? title, text;
  final bool round;
  final int rows;

  final bool moving;
  @override
  State<EmptyLines> createState() => _EmptyLinesState();
}

class _EmptyLinesState extends State<EmptyLines>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final Timer _wait;
  bool _on = false;

  @override
  void initState() {
    super.initState();
    _wait = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => _on = true),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _move();
  }

  @override
  void didUpdateWidget(EmptyLines old) {
    super.didUpdateWidget(old);
    if (old.moving != widget.moving) _move();
  }

  void _move() => widget.moving && !MediaQuery.disableAnimationsOf(context)
      ? _pulse.repeat(reverse: true).ignore()
      : _pulse.animateTo(0, duration: Duration.zero).ignore();

  @override
  void dispose() {
    _wait.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.look.panel;
    final art = widget.round ? context.fit(58, 50) : context.fit(54, 48);
    final pad = widget.round ? context.fit(9, 7) : context.fit(7, 6);
    Widget bar(double part, double height) => FractionallySizedBox(
      widthFactor: part,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(height / 2),
        ),
      ),
    );
    return AnimatedOpacity(
      opacity: _on ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.title case final title?)
              Semantics(liveRegion: true, child: Heading(title)),
            if (widget.text case final text?) Hint(text),
            RepaintBoundary(
              child: FadeTransition(
                opacity: _pulse.drive(Tween(begin: 1, end: .45)),
                child: Column(
                  children: [
                    for (final (long, short) in const [
                      (.62, .38), (.45, .52), (.7, .3), //
                      (.52, .44), (.6, .35), (.4, .48),
                    ].take(widget.rows))
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: pad),
                        child: Row(
                          children: [
                            Container(
                              width: art,
                              height: art,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(
                                  widget.round ? art / 2 : 10,
                                ),
                              ),
                            ),
                            SizedBox(width: context.fit(14, 12)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  bar(long, 14),
                                  const SizedBox(height: 9),
                                  bar(short, 11),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
