import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/chat_filter.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_page.dart';
import 'package:gramix/ui/features/library/sorting.dart';
import 'package:gramix/ui/features/settings/connection_title.dart';
import 'package:gramix/ui/features/shell/shell.dart';

enum ChatOrder { latest, songs, name }

String _orderName(ChatOrder order) => switch (order) {
  ChatOrder.latest => 'Newest song first',
  ChatOrder.songs => 'Most songs',
  ChatOrder.name => 'Name',
};

class ChatsPage extends ConsumerStatefulWidget {
  const ChatsPage({super.key});
  @override
  ConsumerState<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends ConsumerState<ChatsPage> {
  final _query = TextEditingController();
  ChatFilter _filter = allChats;
  final _list = GlobalKey<TopScrollState>();

  void _show(VoidCallback change) {
    _list.currentState?.restart();
    setState(change);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _sort(ChatOrder now) async {
    final order = await pickOrder(
      context,
      values: ChatOrder.values,
      value: now,
      label: _orderName,
    );
    if (order == null || !mounted) return;
    await ref.read(settingsProvider.notifier).set('chats', order.name);
  }

  @override
  Widget build(BuildContext context) {
    final filter = validFilter(ref, _filter);
    final folder = (ref.watch(chatFoldersProvider).value ?? const [])
        .where((f) => f.id == filter.folder)
        .firstOrNull;
    final order =
        ChatOrder.values.asNameMap()[ref.watch(
          settingsProvider.select((s) => s['chats']),
        )] ??
        ChatOrder.latest;
    final every = ref.watch(everyChatProvider).value;
    // A folder can have archived chats.
    final all = filter.folder == null ? ref.watch(chatsProvider).value : every;
    final archived =
        filter == allChats && (ref.watch(hidesArchiveProvider).value ?? true)
        ? archiveIn(ref.watch(chatFoldersProvider).value)
        : null;
    final want = words(_query.text);
    final chats = [
      for (final c in all ?? const <ChatSongs>[])
        if (fitsFilter(ref, filter, c.chat) &&
            words(c.chat.title).contains(want))
          c,
    ];
    final listed = {for (final c in every ?? const <ChatSongs>[]) c.chat.id};
    final inside = want.isEmpty || filter.folder == null
        ? null
        : ref.watch(inFolderProvider(filter.folder!)).value ?? const <int>{};
    final waiting = want.isEmpty
        ? const <Chat>[]
        : [
            for (final chat
                in ref
                        .watch(waitingChatsProvider(filter.folder != null))
                        .value ??
                    const <Chat>[])
              if (!listed.contains(chat.id) &&
                  (inside?.contains(chat.id) ??
                      fitsFilter(ref, filter, chat)) &&
                  words(chat.title).contains(want))
                chat,
          ];
    switch (order) {
      case ChatOrder.latest:
        break;
      case ChatOrder.songs:
        chats.sort((a, b) => b.songs.compareTo(a.songs));
      case ChatOrder.name:
        final names = {for (final c in chats) c.chat.id: words(c.chat.title)};
        chats.sort((a, b) => names[a.chat.id]!.compareTo(names[b.chat.id]!));
    }
    // Saved Messages stays on top, like in Telegram.
    final saved = chats.where((c) => c.chat.kind == ChatKind.saved).firstOrNull;
    if (saved != null) {
      chats
        ..remove(saved)
        ..insert(0, saved);
    }
    return Scaffold(
      // The keyboard closes when the list scrolls.
      resizeToAvoidBottomInset: false,
      body: TopScroll(
        key: _list,
        title: TabTitle(
          'Chats',
          live: ConnectionTitle.new,
          action: IconButton(
            tooltip: 'Sort chats',
            onPressed: () => _sort(order),
            icon: const Icon(Icons.swap_vert_rounded, size: 28),
          ),
        ),
        pinned: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SearchField(
                controller: _query,
                hint: 'Find a chat',
                onChanged: (_) => _show(() {}),
              ),
            ),
            ChatFilters(
              value: filter,
              onChanged: (to) => _show(() => _filter = to),
            ),
          ],
        ),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            sliver: SliverList.list(
              children: [
                if (folder != null && want.isEmpty) ...[
                  _FolderSongs(folder),
                  const SizedBox(height: 6),
                ],
                if (archived != null && want.isEmpty) ...[
                  RowGroup(
                    children: [
                      GroupRow(
                        icon: Icons.archive_outlined,
                        title: 'Archived',
                        detail: switch (archived.chats.length) {
                          1 => '1 chat',
                          final n => '$n chats',
                        },
                        onTap: () => _show(
                          () => _filter = (kind: null, folder: archive),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
          if (all == null || every == null || every.isEmpty && want.isEmpty)
            const FirstSearch(
              round: true,
              none: Empty(
                Icons.chat_bubble_outline_rounded,
                'No music found',
                'Chats show up here when Gramix finds songs in them.',
              ),
            )
          else if (chats.isEmpty &&
              waiting.isEmpty &&
              (archived == null || want.isNotEmpty))
            EmptySliver(
              want.isEmpty
                  ? const Empty(
                      Icons.chat_bubble_outline_rounded,
                      'Nothing here',
                      'None of these chats has songs yet.',
                    )
                  : noMatches(() => _show(_query.clear)),
            ),
          SliverList.builder(
            itemCount: chats.length,
            itemBuilder: (_, i) => ChatRow(chats[i]),
          ),
          SliverList.builder(
            itemCount: waiting.length,
            itemBuilder: (_, i) => WaitingRow(waiting[i]),
          ),
        ],
      ),
    );
  }
}

/// All songs of a folder in one list.
class _FolderSongs extends ConsumerWidget {
  const _FolderSongs(this.folder);
  final ChatFolder folder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(folderCountProvider(folder.id)).value;
    return RowGroup(
      children: [
        GroupRow(
          icon: Icons.folder_outlined,
          title: 'All songs',
          detail: songs == null ? null : songCount(songs),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SongPage(
                title: folder.name,
                within: Within(folder: folder.id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ChatRow extends ConsumerWidget {
  const ChatRow(this.item, {super.key, this.onOpen});
  final ChatSongs item;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = item.chat;
    final on = ref.watch(
      currentSongProvider.select((s) => s.value?.chatId == chat.id),
    );
    final look = context.look;
    return InkWell(
      onTap: () {
        onOpen?.call();
        Shell.of(context)?.openChat(chat);
      },
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: context.fit(9, 7),
        ),
        child: Row(
          children: [
            ChatArt(chat, size: context.fit(58, 50)),
            SizedBox(width: context.fit(16, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Line.title(chat.title, size: 17),
                  Row(
                    children: [
                      Icon(kindIcon(chat.kind), size: 17, color: look.muted),
                      const SizedBox(width: 6),
                      Flexible(child: Line(songCount(item.songs), size: 14)),
                    ],
                  ),
                ],
              ),
            ),
            if (on)
              Icon(
                Icons.equalizer_rounded,
                color: look.accent,
                semanticLabel: 'Playing from here',
              ),
            Icon(Icons.chevron_right_rounded, color: look.muted),
          ],
        ),
      ),
    );
  }
}
