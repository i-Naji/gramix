import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/features/chats/chats_page.dart';
import 'package:gramix/ui/features/find/far_page.dart';
import 'package:gramix/ui/features/home/home_page.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/library_page.dart';
import 'package:gramix/ui/features/library/song_page.dart';
import 'package:gramix/ui/features/player/player_frame.dart';
import 'package:gramix/ui/features/search/search_page.dart';

/// The four tabs. Each keeps its own pages and scroll position.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  /// Null in the preview, which has no tabs.
  static ShellState? of(BuildContext context) =>
      context.findAncestorStateOfType<ShellState>();
  @override
  ConsumerState<Shell> createState() => ShellState();
}

class ShellState extends ConsumerState<Shell> {
  final _player = GlobalKey<PlayerFrameState>();
  final _tabs = [
    for (final (page, label, icon, on)
        in <(Widget, String, IconData, IconData)>[
          (const HomePage(), 'Home', Icons.home_outlined, Icons.home_rounded),
          (
            const ChatsPage(),
            'Chats',
            Icons.chat_bubble_outline_rounded,
            Icons.chat_bubble_rounded,
          ),
          (
            const SearchPage(),
            'Search',
            Icons.search_rounded,
            Icons.search_rounded,
          ),
          (
            const LibraryPage(),
            'Library',
            Icons.library_music_outlined,
            Icons.library_music_rounded,
          ),
        ])
      (
        page: page,
        label: label,
        icon: icon,
        on: on,
        pages: GlobalKey<NavigatorState>(),
      ),
  ];
  late final _pages = [
    for (final _ in _tabs) _Pages(() => _player.currentState?.unfold()),
  ];
  int _tab = 0;

  /// Tabs are built the first time they are opened.
  final _seen = {0};

  /// [mine] is for one of your chats that has no songs here yet.
  void openChat(Chat chat, {bool mine = false}) {
    final all = ref.read(everyChatProvider).value;
    final far = !mine && all != null && !all.any((c) => c.chat.id == chat.id);
    _tabs[_tab].pages.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => far
            ? FarPage(chat)
            : SongPage(
                title: chat.title,
                within: Within(chat: chat.id),
                chat: chat,
              ),
      ),
    );
  }

  void openArtist(String name) => _tabs[_tab].pages.currentState?.push(
    MaterialPageRoute<void>(
      builder: (_) => SongPage(
        title: withoutChannel(name),
        within: Within(artist: name),
      ),
    ),
  );

  void _select(int tab) {
    if (tab == _tab) {
      final pages = _tabs[tab].pages.currentState;
      if (pages == null) return;
      if (pages.canPop()) return pages.popUntil((route) => route.isFirst);
      return _toTop();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _player.currentState?.unfold();
    setState(() {
      _tab = tab;
      _seen.add(tab);
    });
  }

  void _toTop() {
    FocusManager.instance.primaryFocus?.unfocus();
    final page = _pages[_tab].first?.subtreeContext;
    final list = page == null ? null : PrimaryScrollController.maybeOf(page);
    if (list == null || !list.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) return list.jumpTo(0);
    // From far down, jump closer first.
    final near = 3 * MediaQuery.sizeOf(context).height;
    if (list.offset > near) list.jumpTo(near);
    list
        .animateTo(
          0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        )
        .ignore();
  }

  Future<void> _back() async {
    final player = _player.currentState;
    if (player != null && player.isOpen) return player.close();
    if (await _tabs[_tab].pages.currentState?.maybePop() ?? false) return;
    if (_tab != 0) return _select(0);
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(historyProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      // Or Android would close the app with the player still open.
      child: NotificationListener<NavigationNotification>(
        onNotification: (tab) {
          if (tab.canHandlePop) return false;
          const NavigationNotification(canHandlePop: true).dispatch(context);
          return true;
        },
        child: PlayerFrame(
          key: _player,
          onChat: openChat,
          onArtist: openArtist,
          bar: context.wide
              ? SizedBox(
                  height: max(10, MediaQuery.viewPaddingOf(context).bottom),
                )
              : _TabBar(_tabs, selected: _tab, onSelect: _select),
          side: context.wide
              ? _TabRail(_tabs, selected: _tab, onSelect: _select)
              : null,
          child: IndexedStack(
            index: _tab,
            children: [
              for (final (i, tab) in _tabs.indexed)
                if (_seen.contains(i))
                  TickerMode(
                    enabled: i == _tab,
                    child: HeroControllerScope.none(
                      child: Navigator(
                        key: tab.pages,
                        observers: [_pages[i]],
                        onGenerateRoute: (_) =>
                            MaterialPageRoute<void>(builder: (_) => tab.page),
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pages extends NavigatorObserver {
  _Pages(this.changed);
  final VoidCallback changed;

  ModalRoute<Object?>? first;
  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    if (previousRoute == null && route is ModalRoute) first = route;
    changed();
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) => changed();
}

typedef _Tab = ({
  Widget page,
  String label,
  IconData icon,
  IconData on,
  GlobalKey<NavigatorState> pages,
});

class _TabBar extends StatelessWidget {
  const _TabBar(this.tabs, {required this.selected, required this.onSelect});
  final List<_Tab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // The home indicator of an iPhone needs less room than it asks for.
    final below = max(10.0, MediaQuery.viewPaddingOf(context).bottom - 12);
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, below),
      child: Glass(
        radius: BorderRadius.circular(30),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Row(
            children: [
              for (final (i, tab) in tabs.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == selected,
                    child: Press(
                      radius: 30,
                      onTap: () => onSelect(i),
                      child: _TabFace(tab, on: i == selected),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tabs at the side, on a tablet.
class _TabRail extends StatelessWidget {
  const _TabRail(this.tabs, {required this.selected, required this.onSelect});
  final List<_Tab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SafeArea(
    right: false,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: SizedBox(
        width: 92,
        height: double.infinity,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            top: 14,
            bottom: 14 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            spacing: 10,
            children: [
              for (final (i, tab) in tabs.indexed)
                Semantics(
                  button: true,
                  selected: i == selected,
                  child: Press(
                    radius: 20,
                    onTap: () => onSelect(i),
                    child: SizedBox(
                      width: 76,
                      child: _TabFace(tab, on: i == selected),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TabFace extends StatelessWidget {
  const _TabFace(this.tab, {required this.on});
  final _Tab tab;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final color = on ? context.look.accent : context.look.muted;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.fit(8, 6)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(on ? tab.on : tab.icon, size: context.fit(27, 24), color: color),
          const SizedBox(height: 2),
          Text(
            tab.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
