import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';

/// The list of a tab, with a title that scrolls away.
class TopScroll extends StatefulWidget {
  const TopScroll({
    super.key,
    required this.title,
    this.pinned,
    required this.slivers,
  });
  final Widget title;
  final Widget? pinned;
  final List<Widget> slivers;
  @override
  State<TopScroll> createState() => TopScrollState();
}

class TopScrollState extends State<TopScroll> {
  final _title = GlobalKey();

  double _gone = 0;

  bool get atTop {
    final list = PrimaryScrollController.maybeOf(context);
    return list == null ||
        !list.hasClients ||
        list.offset < (_title.currentContext?.size?.height ?? 0) + 8;
  }

  /// Shows other rows from the first one on.
  void restart() {
    final list = PrimaryScrollController.maybeOf(context);
    if (list == null || !list.hasClients) return;
    final title = _title.currentContext?.size?.height ?? 0;
    final gone = list.offset < title ? 0.0 : title;
    if (gone != _gone) setState(() => _gone = gone);
    list.jumpTo(min(list.offset, title));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: BackdropGroup(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          PinnedHeaderSliver(
            child: Frost(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).top,
                width: double.infinity,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              key: _title,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: widget.title,
            ),
          ),
          if (widget.pinned case final pinned?)
            PinnedHeaderSliver(child: Frost(child: pinned)),
          ...widget.slivers,
          // A short list would pull the title back.
          SliverLayoutBuilder(
            builder: (context, list) => SliverToBoxAdapter(
              child: SizedBox(
                height: max(
                  EndRoom.of(context),
                  _gone == 0
                      ? 0
                      : list.viewportMainAxisExtent +
                            _gone -
                            list.precedingScrollExtent,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// How long a search in the library waits for the next letter.
const searchPause = Duration(milliseconds: 80);

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onClear,
    this.onDone,
    this.busy = false,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  final VoidCallback? onClear;

  final VoidCallback? onDone;

  final bool busy;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    onSubmitted: (_) => onDone?.call(),
    autofocus: autofocus,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: hint,
      isDense: true,
      fillColor: context.look.field,
      prefixIcon: _SearchIcon(busy: busy),
      suffixIcon: ListenableBuilder(
        listenable: controller,
        builder: (_, _) => controller.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: 'Clear',
                onPressed: () {
                  controller.clear();
                  onClear == null ? onChanged('') : onClear!();
                },
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    ),
  );
}

class _SearchIcon extends StatelessWidget {
  const _SearchIcon({required this.busy});
  final bool busy;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 250),
    switchInCurve: const Interval(.4, 1),
    child: busy
        ? SizedBox.square(
            key: const ValueKey('busy'),
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              strokeCap: StrokeCap.round,
              color: context.look.accent,
              semanticsLabel: 'Searching',
            ),
          )
        : const Icon(Icons.search_rounded, key: ValueKey('ready')),
  );
}
