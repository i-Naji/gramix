import 'package:flutter/material.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';

/// Views and reactions of a post.
class FameMark extends StatelessWidget {
  const FameMark(this.fame, {super.key, this.size = 13});
  final Fame fame;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (:views, :reactions, :emoji) = fame;
    if (views == 0 && reactions == 0) return const SizedBox.shrink();
    return Semantics(
      label: [
        if (views > 0) '$views views',
        if (reactions > 0) '$reactions reactions',
      ].join(', '),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (views > 0) ...[
            Icon(
              Icons.visibility_outlined,
              size: size + 2,
              color: context.look.muted,
            ),
            const SizedBox(width: 3),
            Line(shortCount(views), size: size),
          ],
          if (views > 0 && reactions > 0) const SizedBox(width: 8),
          if (reactions > 0)
            Line('$emoji ${shortCount(reactions)}', size: size),
        ],
      ),
    );
  }
}
