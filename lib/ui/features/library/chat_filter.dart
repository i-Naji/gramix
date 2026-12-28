import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/library/feed.dart';

/// The chats of a kind or in a folder. With neither it shows all.
typedef ChatFilter = ({ChatKind? kind, int? folder});

const ChatFilter allChats = (kind: null, folder: null);

/// [filter], or [allChats] when its folder is gone.
ChatFilter validFilter(WidgetRef ref, ChatFilter filter) {
  if (filter.folder == null) return filter;
  final folders = ref.watch(chatFoldersProvider).value ?? const [];
  return folders.any((f) => f.id == filter.folder) ? filter : allChats;
}

bool fitsFilter(WidgetRef ref, ChatFilter filter, Chat? chat) {
  if (filter.kind case final kind?) return chat?.kind == kind;
  if (filter.folder case final id?) {
    final folders = ref.watch(chatFoldersProvider).value ?? const [];
    return chat != null &&
        folders.any((f) => f.id == id && f.chats.contains(chat.id));
  }
  return true;
}

class ChatFilters extends ConsumerWidget {
  const ChatFilters({
    super.key,
    required this.value,
    required this.onChanged,
    this.saved = false,
  });
  final ChatFilter value;
  final ValueChanged<ChatFilter> onChanged;

  final bool saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(chatFoldersProvider).value ?? const [];
    final folders = all.where((f) => f.id != archive);
    return Pills<ChatFilter>(
      values: [
        allChats,
        for (final folder in folders) (kind: null, folder: folder.id),
        (kind: ChatKind.channel, folder: null),
        (kind: ChatKind.group, folder: null),
        if (saved)
          (kind: ChatKind.saved, folder: null)
        else if (value.folder == archive)
          (kind: null, folder: archive),
      ],
      value: value,
      label: (filter) => switch (filter) {
        (kind: _, :final folder?) => drawable(
          all.firstWhere((f) => f.id == folder).name,
        ),
        (kind: ChatKind.channel, folder: _) => 'Channels',
        (kind: ChatKind.group, folder: _) => 'Groups',
        (kind: ChatKind.saved, folder: _) => 'Saved',
        _ => 'All',
      },
      onChanged: onChanged,
    );
  }
}
