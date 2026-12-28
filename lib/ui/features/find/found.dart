import 'package:gramix/ui/features/library/first_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/find/far_page.dart';
import 'package:gramix/ui/features/library/chat_header.dart';
import 'package:gramix/ui/features/find/far_songs.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/shell/shell.dart';

/// Null while we are not connected.
final askProvider = Provider<Invoke?>((ref) {
  final ready = ref.watch(
    sessionProvider.select((s) => s.stage == SessionStage.ready),
  );
  return ready ? ref.read(sessionProvider.notifier).client?.call : null;
});

final foundChatsProvider = FutureProvider.autoDispose
    .family<List<FoundChat>, String>((ref, query) async {
      final ask = ref.watch(askProvider);
      if (ask == null) return const [];
      final online = _online(ref);
      return _met(ref, await online(findChats(ask, query)));
    }, retry: _never);

/// Songs in your chats that a local search does not find.
final foundSongsProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, query) async {
      final ask = ref.watch(askProvider);
      final library = ref.watch(libraryProvider);
      if (ask == null || library == null) return const [];
      final open = ref.watch(hidesArchiveProvider).value ?? true;
      final online = _online(ref);
      final want = words(query).split(' ');
      final found = <String, Song>{};
      var next = '';
      for (var part = 0; part < 3 && found.isEmpty; part++) {
        final last = next;
        final page = await online(
          findSongs(ask, query, offset: last, open: open),
        );
        final known = await library.known(page.songs.map((s) => s.uniqueId));
        for (final song in page.songs) {
          if (known.contains(song.uniqueId) &&
              want.every(foldedName(song.title, song.artist).contains)) {
            continue;
          }
          found[song.uniqueId.isEmpty ? song.key : song.uniqueId] = song;
        }
        next = page.next;
        if (next.isEmpty || next == last || !ref.mounted) break;
      }
      return [...found.values];
    }, retry: _never);

final similarProvider = FutureProvider.autoDispose.family<List<FoundChat>, int>(
  (ref, channel) async {
    final ask = ref.watch(askProvider);
    if (ask == null) return const [];
    return _met(ref, await similarChats(ask, channel));
  },
  retry: _never,
);

/// A second try can cost one of the few searches.
Duration? _never(int count, Object error) => null;

/// Asks again when the connection comes back.
Future<T> Function<T>(Future<T> answer) _online(Ref ref) {
  var lost = false, back = false;
  ref.listen(
    sessionProvider.select((s) => s.connection == 'connectionStateReady'),
    (_, ready) {
      if (!ready) return;
      back = true;
      if (lost) ref.invalidateSelf();
    },
  );
  return <T>(answer) async {
    try {
      return await answer;
    } catch (_) {
      lost = true;
      if (back && ref.mounted) ref.invalidateSelf();
      rethrow;
    }
  };
}

/// Lets songs from these chats show where they are from.
List<FoundChat> _met(Ref ref, List<FoundChat> chats) {
  final library = ref.read(libraryProvider);
  for (final found in chats) {
    library?.meet(found.chat);
  }
  return chats;
}

/// `Channel, 1,292 songs, 12.4K subscribers`.
String foundDetail(Chat chat, int members, {int? songs}) => [
  kindName(chat.kind),
  if (songs == 0) 'no songs' else if (songs != null) songCount(songs),
  if (members > 0)
    '${shortCount(members)} '
        '${chat.kind == ChatKind.channel ? 'subscribers' : 'members'}',
].join(', ');

String why(Object error) =>
    error is Problem ? error.message : 'Telegram did not answer. Try again.';

class FoundRow extends StatelessWidget {
  const FoundRow(this.found, {super.key, this.onOpen});
  final FoundChat found;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return InkWell(
      onTap: () {
        onOpen?.call();
        openFar(context, found.chat, members: found.members);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            ChatArt(found.chat, size: 54),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Line.title(found.chat.title, size: 16),
                  Line(
                    foundDetail(found.chat, found.members, songs: found.songs),
                    size: 14,
                  ),
                ],
              ),
            ),
            if (found.joined) Line('Joined', size: 13, color: look.accent),
            Icon(Icons.chevron_right_rounded, color: look.muted),
          ],
        ),
      ),
    );
  }
}

/// One of your chats that has no songs here yet.
class WaitingRow extends StatelessWidget {
  const WaitingRow(this.chat, {super.key, this.onOpen});
  final Chat chat;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return InkWell(
      onTap: () {
        onOpen?.call();
        Shell.of(context)?.openChat(chat, mine: true);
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
                  const Line('Open to look for songs', size: 14),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: look.muted),
          ],
        ),
      ),
    );
  }
}

class SimilarButton extends StatelessWidget {
  const SimilarButton(this.chat, {super.key});
  final Chat chat;
  @override
  Widget build(BuildContext context) => OnPicture(
    tooltip: 'Similar channels',
    icon: Icons.hub_outlined,
    onPressed: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => SimilarPage(chat))),
  );
}

class SimilarPage extends ConsumerWidget {
  const SimilarPage(this.chat, {super.key});
  final Chat chat;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(similarProvider(chat.id));
    return Scaffold(
      appBar: AppBar(title: Line.title('Like ${chat.title}', size: 20)),
      body: switch (found) {
        AsyncData(value: []) => const _Middle(
          'Telegram knows no channels like this one.',
        ),
        AsyncData(:final value) => ListView.builder(
          itemCount: value.length,
          itemBuilder: (_, i) => FoundRow(value[i]),
        ),
        AsyncError(:final error) => _Middle(why(error)),
        _ => const SingleChildScrollView(
          child: EmptyLines(round: true, moving: true),
        ),
      },
    );
  }
}

class _Middle extends StatelessWidget {
  const _Middle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Hint(text),
    ),
  );
}

/// For when many pages had no song, but there are more.
class LookFurther extends StatefulWidget {
  const LookFurther(this.songs, {super.key});
  final FarSongs songs;
  @override
  State<LookFurther> createState() => _LookFurtherState();
}

class _LookFurtherState extends State<LookFurther> {
  bool _busy = false;

  Future<void> _more() async {
    setState(() => _busy = true);
    await widget.songs.more();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Hint('No songs so far.'),
      TextButton(
        onPressed: _busy ? null : _more,
        child: Text(_busy ? 'Looking…' : 'Look further'),
      ),
    ],
  );
}
