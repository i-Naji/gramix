import 'package:flutter/material.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/fade_line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/theme.dart';

final _breaks = RegExp(r'[\r\n\u2028\u2029]+');
final _firstLetter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');

/// The direction of a title, by its first letter.
TextDirection directionOf(String text) {
  final letter = _firstLetter.stringMatch(text);
  return letter != null && _rightToLeft.hasMatch(letter)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 12;

/// One line of text that fades out where it doesn't fit.
class Line extends StatelessWidget {
  const Line(
    this.text, {
    super.key,
    this.size = 13,
    this.weight,
    this.color,
    this.lines = 1,
    this.moves = false,
    this.moved = 0,
    this.onMoved,
  }) : _title = false;
  const Line.title(
    this.text, {
    super.key,
    this.size = 15,
    this.color,
    this.lines = 1,
    this.moves = false,
    this.moved = 0,
    this.onMoved,
  }) : weight = null,
       _title = true;
  final String text;
  final double size;
  final FontWeight? weight;
  final Color? color;

  final int? lines;

  final bool moves;

  /// [onMoved] of one line can drive [moved] of a copy.
  final double moved;
  final ValueChanged<double>? onMoved;
  final bool _title;

  @override
  Widget build(BuildContext context) {
    final direction = directionOf(text);
    final words = Text(
      switch (drawable(text)) {
        '' when text.isNotEmpty => 'No name',
        // Titles can have line breaks.
        final shown when lines == 1 => shown.replaceAll(_breaks, ' '),
        final shown => shown,
      },
      maxLines: lines,
      softWrap: lines != 1,
      overflow: switch (lines) {
        null => TextOverflow.clip,
        1 => TextOverflow.visible,
        _ => TextOverflow.ellipsis,
      },
      textDirection: direction,
      textAlign: TextAlign.left,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight ?? (_title ? firm : FontWeight.w400),
        color: color ?? (_title ? context.look.text : context.look.muted),
        height: 1.35,
        // Letter spacing would break up Persian words.
        letterSpacing: direction == TextDirection.rtl ? 0 : spacing(size),
      ),
    );
    if (lines != 1) return words;
    return moves
        ? MovingLine(
            text: text,
            direction: direction,
            onMoved: onMoved,
            child: words,
          )
        : FadeLine(
            direction: direction,
            moved: moved == 0 ? null : AlwaysStoppedAnimation(moved),
            child: words,
          );
  }
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: TextStyle(fontSize: 20, height: 1.3, fontWeight: heavy),
      ),
    ),
  );
}

/// The title of a tab, with a button beside it.
class TabTitle extends StatelessWidget {
  const TabTitle(this.text, {super.key, this.live, this.action});
  final String text;
  final Widget Function(Widget title)? live;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final size = context.fit(28, 26);
    final title = FittedBox(
      fit: BoxFit.scaleDown,
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            fontSize: size,
            height: 1.3,
            letterSpacing: spacing(size),
            fontWeight: heavy,
          ),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: live?.call(title) ?? title,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// A row of choices, one of them on.
class Pills<T> extends StatelessWidget {
  const Pills({
    super.key,
    required this.values,
    required this.value,
    required this.label,
    required this.onChanged,
  });
  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.only(left: 16, right: 8, bottom: 2),
    child: Row(
      children: [
        for (final each in values)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Pill(
              label(each),
              on: each == value,
              onTap: () => onChanged(each),
            ),
          ),
      ],
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.on = false, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Semantics(
      selected: on,
      button: true,
      child: Press(
        radius: 24,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(
                horizontal: context.fit(16, 13),
                vertical: context.fit(8, 6),
              ),
              decoration: BoxDecoration(
                color: on ? look.fill : look.field,
                border: Border.all(color: on ? look.fill : look.edge),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                text,
                // An emoji is taller than the letters.
                strutStyle: const StrutStyle(
                  fontSize: 14,
                  height: 1.4,
                  forceStrutHeight: true,
                ),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: on ? Colors.white : look.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows that belong together, with lines between them.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
    color: context.look.panel,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: context.look.line),
    ),
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(indent: 56),
          child,
        ],
      ],
    ),
  );
}

class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.onTap,
    this.color,
    this.opens = true,
  });

  /// Shows an arrow, for a row that leads to another page.
  final bool opens;
  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: color ?? context.look.accent),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Line.title(title, size: 16, color: color, lines: 2),
            ),
            if (detail != null) ...[
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Line(detail!, size: 14),
                ),
              ),
            ],
            if (opens) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: context.look.muted),
            ],
          ],
        ),
      ),
    ),
  );
}

class Hint extends StatelessWidget {
  const Hint(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      style: TextStyle(fontSize: 15, color: context.look.muted, height: 1.45),
    ),
  );
}
