import 'dart:async';

import 'package:gramix/ui/features/library/first_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';

/// Lets you pick a chat, and sends the song there.
Future<void> sendTo(BuildContext context, WidgetRef ref, Song song) async {
  final to = await showSheet<Chat>(context, builder: (_) => const _Places());
  if (to == null || !context.mounted) return;
  // A tap by mistake would be visible to others.
  if (to.kind != ChatKind.saved &&
      !await askYes(
        context,
        title: 'Send to ${to.title}?',
        text: _what(ref, song),
        yes: 'Send',
      )) {
    return;
  }
  if (!context.mounted) return;
  final client = ref.read(sessionProvider.notifier).client;
  if (client == null) {
    return say(context, 'You are not connected.', wrong: true);
  }
  try {
    final arrived = await delivered(
      client.messageUpdates,
      () => sendSong(client.call, song, to.id),
      onSlow: () {
        if (!context.mounted) return;
        say(
          context,
          'Still on its way to ${to.title}. The connection is slow.',
          icon: Icons.schedule_rounded,
        );
      },
    );
    if (arrived && context.mounted) say(context, 'Sent to ${to.title}');
  } catch (error) {
    if (context.mounted) say(context, why(error), wrong: true);
  }
}

String _what(WidgetRef ref, Song song) {
  if (song.messageId <= 0) return song.title;
  final chat = ref.read(chatProvider(song.chatId))?.title ?? '';
  final from = chat.isEmpty ? 'The post' : 'The post from $chat';
  return '${song.title}\n\n$from goes with it, and what is written there.';
}

final _placesProvider = FutureProvider.autoDispose.family<List<Chat>, String>((
  ref,
  query,
) async {
  final ask = ref.watch(askProvider);
  if (ask == null) throw const NoConnection('You are not connected.');
  return placesToSend(ask, query: query);
}, retry: (_, _) => null);

class _Places extends ConsumerStatefulWidget {
  const _Places();
  @override
  ConsumerState<_Places> createState() => _PlacesState();
}

class _PlacesState extends ConsumerState<_Places> {
  Timer? _typing;
  String _query = '';

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _search(String text) {
    _typing?.cancel();
    _typing = Timer(
      const Duration(milliseconds: 250),
      () => setState(() => _query = text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(_placesProvider(_query));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Heading('Send to'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: _search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Chat name',
                  prefixIcon: const Icon(Icons.search_rounded),
                  fillColor: Theme.of(context).scaffoldBackgroundColor,
                ),
              ),
            ),
            Expanded(
              child: switch (places) {
                AsyncData(value: []) => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Hint('No chats match.'),
                ),
                AsyncData(:final value) => ListView.builder(
                  itemCount: value.length,
                  itemBuilder: (_, i) => InkWell(
                    onTap: () => Navigator.pop(context, value[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          ChatArt(value[i], size: 48),
                          const SizedBox(width: 14),
                          Expanded(child: Line.title(value[i].title, size: 16)),
                        ],
                      ),
                    ),
                  ),
                ),
                AsyncError(:final error) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Hint(why(error)),
                ),
                _ => const SingleChildScrollView(
                  child: EmptyLines(round: true, moving: true),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
