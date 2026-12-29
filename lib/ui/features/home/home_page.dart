import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/logo.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/library/chat_filter.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_row.dart';
import 'package:gramix/ui/features/settings/connection_title.dart';
import 'package:gramix/ui/features/settings/proxy_page.dart';
import 'package:gramix/ui/features/settings/settings_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _list = GlobalKey<TopScrollState>();
  ChatFilter _filter = allChats;

  @override
  Widget build(BuildContext context) {
    final every = ref.watch(everyChatProvider).value;
    final byId = {for (final c in every ?? const <ChatSongs>[]) c.chat.id: c};
    final filter = validFilter(ref, _filter);
    // A folder can have archived chats.
    final chats = filter.folder == null
        ? ref.watch(chatsProvider).value
        : every;
    bool fits(int chat) => fitsFilter(ref, filter, byId[chat]?.chat);
    final recent = [
      for (final song in ref.watch(recentProvider).value ?? const <Song>[])
        if (fits(song.chatId)) song,
    ];
    final fresh = [
      for (final c in chats ?? const <ChatSongs>[])
        if (fits(c.chat.id)) c,
    ];
    return Scaffold(
      body: TopScroll(
        key: _list,
        title: const Column(children: [_Top(), _Trouble(), _Damaged()]),
        pinned: ChatFilters(
          value: filter,
          saved: true,
          onChanged: (to) {
            _list.currentState?.restart();
            setState(() => _filter = to);
          },
        ),
        slivers: [
          if (recent.isNotEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
              sliver: SliverToBoxAdapter(child: Heading('Recently played')),
            ),
          if (recent.isNotEmpty) SliverToBoxAdapter(child: _Covers(recent)),
          if (fresh.isNotEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
              sliver: SliverToBoxAdapter(child: Heading('New in chats')),
            )
          else if (chats == null || every == null || every.isEmpty)
            const FirstSearch(
              none: Empty(
                Icons.music_note_outlined,
                'No music here yet',
                'Songs that are posted in your chats show up by themselves.',
              ),
            )
          else
            const EmptySliver(
              Empty(
                Icons.music_note_outlined,
                'Nothing here',
                'None of these chats has songs yet.',
              ),
            ),
          SliverList.builder(
            itemCount: fresh.length > 30 ? 30 : fresh.length,
            itemBuilder: (context, i) {
              final c = fresh[i], chat = c.chat, latest = c.latest;
              return SongRow(
                latest,
                chat: chat,
                onTap: () =>
                    playWithin(ref, Within(chat: chat.id), from: latest),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Top extends ConsumerWidget {
  const _Top();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref
        .watch(everyChatProvider)
        .value
        ?.where((c) => c.chat.kind == ChatKind.saved)
        .firstOrNull
        ?.chat;
    return SizedBox(
      height: context.fit(60, 56),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConnectionTitle(GramixName(height: context.fit(40, 36))),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
            ),
            padding: EdgeInsets.zero,
            icon: saved == null
                ? CircleAvatar(
                    radius: context.fit(21, 18),
                    backgroundColor: context.look.panel,
                    child: Icon(
                      Icons.person_rounded,
                      color: context.look.muted,
                    ),
                  )
                : ChatArt(
                    Chat(
                      saved.id,
                      '',
                      kind: ChatKind.person,
                      photo: saved.photo,
                    ),
                    size: context.fit(42, 36),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Why we are not connected, and the way to fix it.
class _Trouble extends ConsumerWidget {
  const _Trouble();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (issue, busy) = ref.watch(
      sessionProvider.select((s) => (s.issue, s.busy)),
    );
    if (issue == null) return const SizedBox.shrink();
    return _Notice(
      issue,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const ProxyPage())),
          child: const Text('Connection'),
        ),
        TextButton(
          onPressed: busy ? null : ref.read(sessionProvider.notifier).connect,
          child: const Text('Try again'),
        ),
      ],
    );
  }
}

/// Offers a new library when this one can't be read.
class _Damaged extends ConsumerWidget {
  const _Damaged();

  Future<void> _replace(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider.notifier);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Make a new list?'),
        content: const Text(
          'Songs come back from your chats. Likes, playlists, the list of '
          'downloads and what you listened to were only on this phone, and '
          'will be gone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Make a new list'),
          ),
        ],
      ),
    );
    if (yes == true) await session.replaceLibrary();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(sessionProvider.select((s) => s.library));
    if (sync == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: sync.library.damaged,
      builder: (context, damaged, _) => !damaged
          ? const SizedBox.shrink()
          : _Notice(
              'The list of songs on this phone is damaged and can\'t be read. '
              'Your chats and songs in Telegram are fine.',
              actions: [
                TextButton(
                  onPressed: () => _replace(context, ref),
                  child: const Text('Make a new list'),
                ),
              ],
            ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.actions});
  final String text;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
    decoration: BoxDecoration(
      color: context.look.panel,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(liveRegion: true, child: Text(text)),
        OverflowBar(alignment: MainAxisAlignment.end, children: actions),
      ],
    ),
  );
}

class _Covers extends ConsumerWidget {
  const _Covers(this.songs);
  final List<Song> songs;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = context.fit(164, 144);
    final words =
        MediaQuery.textScalerOf(context).scale(16) * 1.35 +
        MediaQuery.textScalerOf(context).scale(14) * 1.35;
    return SizedBox(
      height: size + 14 + words + 12,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: songs.length,
        separatorBuilder: (_, _) => SizedBox(width: context.fit(14, 12)),
        itemBuilder: (context, i) => SizedBox(
          width: size,
          child: Press(
            radius: 14,
            onTap: () => playSongs(ref, songs, start: i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SongArt(songs[i], size: size, radius: 14),
                const SizedBox(height: 8),
                Line.title(songs[i].title, size: 16),
                Line(songs[i].artist, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
