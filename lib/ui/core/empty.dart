import 'package:flutter/material.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/theme.dart';

typedef EmptyAction = ({String label, void Function(BuildContext) onTap});

/// A page or a list with nothing in it, and what to do about it.
class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.text, {super.key, this.action});
  final IconData icon;
  final String title, text;
  final EmptyAction? action;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Mark(icon, size: 80),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, height: 1.3, fontWeight: firm),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, height: 1.45, color: look.muted),
              ),
              if (action case (:final label, :final onTap)) ...[
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                  ),
                  onPressed: () => onTap(context),
                  child: Text(label),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Empty noMatches(VoidCallback onClear) => Empty(
  Icons.search_off_rounded,
  'No matches',
  'Try another name or fewer words.',
  action: (label: 'Clear search', onTap: (_) => onClear()),
);

/// An [Empty] for the rest of a page.
class EmptySliver extends StatelessWidget {
  const EmptySliver(this.child, {super.key});
  final Empty child;
  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, EndRoom.of(context)),
      child: Align(alignment: const Alignment(0, -.16), child: child),
    ),
  );
}

/// An [Empty] that is the whole page.
class EmptyPage extends StatelessWidget {
  const EmptyPage(this.child, {super.key});
  final Empty child;
  @override
  Widget build(BuildContext context) =>
      CustomScrollView(slivers: [EmptySliver(child)]);
}

/// An [Empty] in a single row.
class EmptyRow extends StatelessWidget {
  const EmptyRow(
    this.icon,
    this.title,
    this.text, {
    super.key,
    required this.onTap,
  });
  final IconData icon;
  final String title, text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Press(
      radius: 16,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: look.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: look.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              _Mark(icon, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Line.title(title, size: 16, lines: 2),
                    Line(text, size: 14, lines: 3),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.icon, {required this.size});
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.look.accent.withValues(alpha: .13),
      ),
      child: Icon(icon, size: size * .45, color: context.look.accent),
    ),
  );
}
