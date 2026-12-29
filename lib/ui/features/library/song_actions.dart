import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/platform/phone.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/sleep_timer.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/player/sleep_sheet.dart';
import 'package:gramix/ui/features/post/comments_page.dart';
import 'package:gramix/ui/features/post/reactions.dart';
import 'package:gramix/ui/features/post/send_sheet.dart';

IconData kindIcon(ChatKind kind) => switch (kind) {
  ChatKind.channel => Icons.campaign_outlined,
  ChatKind.group => Icons.group_outlined,
  ChatKind.saved => Icons.bookmark_border_rounded,
  ChatKind.person => Icons.person_outline_rounded,
  ChatKind.unknown => Icons.chat_bubble_outline_rounded,
};

String kindName(ChatKind kind) => switch (kind) {
  ChatKind.channel => 'Channel',
  ChatKind.group => 'Group',
  ChatKind.saved => 'Saved',
  ChatKind.person || ChatKind.unknown => 'Chat',
};

/// Longer queues make every save slow.
const queueLength = 500;

/// [list] is where the songs are from, if there is more of it than [songs].
Future<void> playSongs(
  WidgetRef ref,
  List<Song> songs, {
  int start = 0,
  bool shuffled = false,
  SongList? list,
}) {
  final session = ref.read(sessionProvider.notifier);
  return ref
      .read(playbackProvider)
      .playAll(
        [for (final song in songs) session.playableFrom(song)],
        start: start,
        shuffle: shuffled,
        source: list == null ? null : session.sourceOf(list),
        list: list,
      );
}

/// Plays a list that is loaded only in part, from [index] on.
Future<void> playLoaded(
  WidgetRef ref,
  List<Song> songs,
  int index, {
  required bool shuffled,
  required SongList list,
}) {
  final from = max(0, min(index - 100, songs.length - queueLength));
  return playSongs(
    ref,
    songs.skip(from).take(queueLength).toList(),
    start: index - from,
    shuffled: shuffled,
    list: list,
  );
}

/// Plays [from] and what comes after it, or everything [within].
Future<bool> playWithin(
  WidgetRef ref,
  Within within, {
  Song? from,
  String query = '',
  bool? shuffled,
  SongOrder order = SongOrder.newest,
}) async {
  final library = ref.read(libraryProvider);
  if (library == null) return true;
  final mix = shuffled ?? isShuffled(ref);
  // A tapped song starts at once. The player asks for the rest.
  final songs = from != null
      ? [from]
      : await library.page(
          query: query,
          within: within,
          limit: queueLength,
          shuffled: mix,
          order: order,
        );
  if (songs.isEmpty) return false;
  if (!ref.context.mounted) return true;
  await playSongs(
    ref,
    songs,
    shuffled: mix,
    list: SongList(within, query: query, order: order),
  );
  return true;
}

bool isShuffled(WidgetRef ref) =>
    ref.read(playbackProvider).playQueue.value.shuffled;

Future<void> openPost(BuildContext context, WidgetRef ref, Song song) async {
  final link = await ref.read(sessionProvider.notifier).client?.linkTo(song);
  if (link != null && await openLink(link)) return;
  if (context.mounted) {
    say(context, 'This post can\'t be opened right now.', wrong: true);
  }
}

class LikeButton extends ConsumerWidget {
  const LikeButton(this.song, {super.key, this.size = 24});
  final Song song;
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    if (library == null || song.uniqueId.isEmpty) {
      return const SizedBox.shrink();
    }
    final on = ref.watch(
      likesProvider.select((l) => l.value?.contains(song.uniqueId) ?? false),
    );
    return IconButton(
      tooltip: on ? 'Remove from liked songs' : 'Like',
      onPressed: () {
        unawaited(HapticFeedback.lightImpact());
        library.like(song, !on);
      },
      icon: Icon(
        on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        size: size,
        color: on ? context.look.accent : null,
      ),
    );
  }
}

/// The menu of a song. [playlist] is the one it was opened from.
Future<void> showSong(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  int? playlist,
  ValueChanged<Chat>? onChat,
  bool playing = false,
}) async {
  final act = await showSheet<VoidCallback>(
    context,
    builder: (_) => _SongSheet(
      song,
      playlist: playlist,
      onChat: onChat,
      playing: playing,
      onSend: () => unawaited(sendTo(context, ref, song)),
      onSleep: () => unawaited(askSleep(context, ref.read(sleepTimerProvider))),
      onView: () => unawaited(openPost(context, ref, song)),
    ),
  );
  if (!context.mounted || act == null) return;
  act();
}

class _SongSheet extends ConsumerWidget {
  const _SongSheet(
    this.song, {
    this.playlist,
    this.onChat,
    this.playing = false,
    required this.onSend,
    required this.onSleep,
    required this.onView,
  });
  final bool playing;
  final Song song;
  final int? playlist;
  final ValueChanged<Chat>? onChat;
  final VoidCallback onSend, onSleep, onView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var copies = ref.watch(copiesProvider(song.uniqueId)).value ?? const [];
    // A song from Telegram is not in the library.
    if (copies.isEmpty) {
      final chat = ref.watch(chatProvider(song.chatId));
      if (chat != null) copies = [(chat: chat, song: song)];
    }
    final post = ref.watch(postProvider(song)).value;
    final library = ref.watch(libraryProvider);
    final session = ref.read(sessionProvider.notifier);
    final audio = ref.read(playbackProvider);
    final idle = audio.playQueue.value.current == null;
    final messenger = ScaffoldMessenger.of(context);
    void done(String text) {
      Navigator.pop(context);
      sayWith(messenger, text);
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SongArt(song, size: 96, radius: 14),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Line.title(song.title, size: 20, lines: null),
                    if (song.artist.isNotEmpty)
                      Line(song.artist, size: 15, lines: null),
                    Line(clock(song.duration), size: 14),
                  ],
                ),
              ),
              LikeButton(song, size: 28),
            ],
          ),
          if (post != null) _Post(song, post),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              audio.playNext(session.playableFrom(song));
              idle ? Navigator.pop(context) : done('Playing next');
            },
            child: Text(idle ? 'Play' : 'Play next'),
          ),
          const SizedBox(height: 4),
          if (!idle)
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Add to queue'),
              onTap: () {
                audio.addLast(session.playableFrom(song));
                done('Added to queue');
              },
            ),
          if (playing)
            ListTile(
              leading: const Icon(Icons.volume_up_outlined),
              title: const Text('Speaker'),
              onTap: () async {
                Navigator.pop(context);
                if (await pickOutput()) return;
                sayWith(
                  messenger,
                  'This phone has no list of speakers to show.',
                  wrong: true,
                );
              },
            ),
          if (playing) ...[
            ListTile(
              leading: const Icon(Icons.bedtime_outlined),
              title: const Text('Sleep timer'),
              onTap: () => Navigator.pop(context, onSleep),
            ),
            if (hasLink(song))
              ListTile(
                enabled: ref.watch(
                  sessionProvider.select((s) => s.stage == SessionStage.ready),
                ),
                leading: const Icon(Icons.telegram),
                title: const Text('View in chat'),
                onTap: () => Navigator.pop(context, onView),
              ),
          ],
          if (ref.watch(askProvider) != null &&
              (song.messageId > 0 || song.remoteId.isNotEmpty))
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: const Text('Send to a chat'),
              onTap: () => Navigator.pop(context, onSend),
            ),
          if (library != null && song.uniqueId.isNotEmpty) ...[
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('Add to playlist'),
              onTap: () async {
                final name = await _choose(context, library);
                if (name != null && context.mounted) done('Added to $name');
              },
            ),
            SaveTile(song),
            if (playlist case final from?)
              ListTile(
                leading: const Icon(Icons.remove_rounded),
                title: const Text('Remove from this playlist'),
                onTap: () {
                  library.removeFrom(from, song);
                  done('Removed');
                },
              ),
          ],
          if (copies.isNotEmpty) ...[
            const SizedBox(height: 20),
            Heading(
              copies.length == 1
                  ? 'Found in 1 chat'
                  : 'Found in ${copies.length} chats',
            ),
            for (final copy in copies.take(5))
              _Copy(
                copy.chat,
                copy.song,
                onOpen: onChat == null
                    ? null
                    : () => Navigator.pop(context, () => onChat!(copy.chat)),
              ),
          ],
        ],
      ),
    );
  }

  /// The name of the playlist the song went to.
  Future<String?> _choose(BuildContext context, Library library) async {
    final lists = await library.playlists().first;
    if (!context.mounted) return null;
    final id = await showSheet<int>(
      context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: Icon(Icons.add_rounded, color: context.look.accent),
            title: const Text('New playlist'),
            onTap: () => Navigator.pop(context, -1),
          ),
          for (final list in lists)
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: Line.title(list.name),
              subtitle: Line(songCount(list.songs)),
              onTap: () => Navigator.pop(context, list.id),
            ),
        ],
      ),
    );
    if (id == null || !context.mounted) return null;
    if (id >= 0) {
      await library.addTo(id, song);
      return lists.firstWhere((l) => l.id == id).name;
    }
    final name = await askName(context, title: 'New playlist');
    if (name == null) return null;
    await library.addTo(await library.addPlaylist(name), song);
    return name;
  }
}

/// Views, reactions and the caption of a post.
class _Post extends ConsumerWidget {
  const _Post(this.song, this.post);
  final Song song;
  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = ref.watch(showPostsProvider);
    final caption = words && post.parts.isNotEmpty;
    final comments = words && post.open && hasLink(song);
    final facts =
        post.views > 0 ||
        post.reactions.isNotEmpty ||
        ref.watch(askProvider) != null;
    if (!caption && !comments && !facts) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (caption) ...[_Caption(song, post), const SizedBox(height: 10)],
          if (facts) Reactions(song, post),
          if (comments)
            TextButton.icon(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero,
              ),
              onPressed: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(builder: (_) => CommentsPage(song)),
              ),
              icon: const Icon(Icons.mode_comment_outlined, size: 18),
              label: Text(switch (post.comments) {
                0 => 'Write a comment',
                1 => '1 comment',
                final many => '${shortCount(many)} comments',
              }),
            ),
        ],
      ),
    );
  }
}

/// The caption. Times in it go to that place in the song.
class _Caption extends ConsumerStatefulWidget {
  const _Caption(this.song, this.post);
  final Song song;
  final Post post;
  @override
  ConsumerState<_Caption> createState() => _CaptionState();
}

class _CaptionState extends ConsumerState<_Caption> {
  final _taps = <TapGestureRecognizer>[];
  late List<InlineSpan> _spans;
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _write();
  }

  @override
  void didUpdateWidget(_Caption old) {
    super.didUpdateWidget(old);
    if (old.post != widget.post) _write();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  void _drop() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  void _write() {
    _drop();
    final accent = TextStyle(color: context.look.accent);
    _spans = [
      for (final part in widget.post.parts)
        if (part.link == null && part.at == null)
          TextSpan(text: drawable(part.text))
        else
          TextSpan(text: part.text, style: accent, recognizer: _tap(part)),
    ];
  }

  TapGestureRecognizer _tap(PostPart part) {
    final tap = TapGestureRecognizer()
      ..onTap = () async {
        if (part.at case final at?) {
          final session = ref.read(sessionProvider.notifier);
          await ref
              .read(playbackProvider)
              .playAt(session.playableFrom(widget.song), at);
        } else if (hides(part) &&
            !await askYes(
              context,
              title: 'Open this link?',
              text: '${part.link}',
              yes: 'Open',
            )) {
          return;
        } else if (!await openLink(part.link!) && mounted) {
          say(context, 'This link can\'t be opened.', wrong: true);
        }
      };
    _taps.add(tap);
    return tap;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      const style = TextStyle(fontSize: 15, height: 1.5);
      final text = TextSpan(children: _spans);
      final direction = directionOf(widget.post.text);
      final probe = TextPainter(
        text: TextSpan(
          style: DefaultTextStyle.of(context).style.merge(style),
          children: _spans,
        ),
        maxLines: 4,
        textDirection: direction,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: size.maxWidth);
      final long = probe.didExceedMaxLines;
      probe.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            text,
            maxLines: _open ? null : 4,
            overflow: _open ? null : TextOverflow.ellipsis,
            textDirection: direction,
            style: style,
          ),
          if (long)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => setState(() => _open = !_open),
                child: Text(_open ? 'Show less' : 'Show all'),
              ),
            ),
        ],
      );
    },
  );
}

class _Copy extends ConsumerWidget {
  const _Copy(this.chat, this.song, {required this.onOpen});
  final Chat chat;
  final Song song;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    onTap: onOpen,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          ChatArt(chat, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Line.title(chat.title, size: 16),
                Line(day(song.date)),
              ],
            ),
          ),
          if (hasLink(song))
            IconButton(
              tooltip: 'Open the post in Telegram',
              onPressed: () => openPost(context, ref, song),
              icon: const Icon(Icons.north_east_rounded),
            ),
        ],
      ),
    ),
  );
}

/// Asks for a name. Null when it was cancelled.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title, initial),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.title, this.initial);
  final String title, initial;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => GlassDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
