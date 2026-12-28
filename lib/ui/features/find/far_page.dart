import 'dart:async';
import 'dart:math';

import 'package:gramix/ui/features/library/first_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/features/find/far_songs.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/chat_header.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_row.dart';

Future<void> openFar(BuildContext context, Chat chat, {int members = 0}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => FarPage(chat, members: members)),
    );

/// The songs of a channel you are not in, or on a profile.
class FarPage extends ConsumerStatefulWidget {
  const FarPage(this.chat, {super.key, this.members = 0});
  final Chat chat;
  final int members;
  @override
  ConsumerState<FarPage> createState() => _FarPageState();
}

class _FarPageState extends ConsumerState<FarPage> {
  late final _songs = FarSongs(_page);
  Joined? _joined;
  bool _joining = false;

  Chat get chat => widget.chat;
  bool get _profile => chat.kind == ChatKind.person;

  @override
  void initState() {
    super.initState();
    ref.read(libraryProvider)?.meet(chat);
    unawaited(_look());
  }

  Future<void> _look() async {
    final ask = ref.read(askProvider);
    if (ask == null || _profile) return;
    try {
      final found = await foundChat(ask, chat.id);
      if (mounted && found!.joined) setState(() => _joined = Joined.yes);
    } catch (_) {
      // The button stays, and joining shows the error.
    }
  }

  @override
  void dispose() {
    _songs.dispose();
    super.dispose();
  }

  Future<ChatAudioPage> _page(int from) async {
    final client = ref.read(sessionProvider.notifier).client;
    if (client == null) throw const NoConnection('You are not connected.');
    if (!_profile) return client.chatAudio(chat.id, from: from);
    return profileSongs(client.call, chat.id, offset: from);
  }

  Future<void> _play(int index, {bool? shuffled}) => playLoaded(
    ref,
    _songs.songs,
    index,
    shuffled: shuffled ?? isShuffled(ref),
    list: _profile ? SongList.profile(chat.id) : SongList.channel(chat.id),
  );

  Future<void> _join() async {
    final ask = ref.read(askProvider);
    if (ask == null || _joining) return;
    final sync = ref.read(sessionProvider).library;
    setState(() => _joining = true);
    String? problem;
    try {
      final joined = await joinChat(ask, chat.id);
      if (joined == Joined.yes) await sync?.joined(chat);
      if (joined == Joined.no) {
        problem = 'This one can only be joined in Telegram.';
      } else {
        _joined = joined;
      }
    } catch (error) {
      problem = why(error);
    }
    if (!mounted) return;
    setState(() => _joining = false);
    if (problem != null) say(context, problem, wrong: true);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(askProvider) != null;
    return Scaffold(
      body: ListenableBuilder(
        listenable: _songs,
        builder: (context, _) {
          final songs = _songs.songs;
          return CustomScrollView(
            slivers: [
              ChatHeader(
                chat,
                title: chat.title,
                detail: _profile
                    ? 'Music on their profile'
                    : foundDetail(chat, widget.members),
                actions: [
                  if (chat.kind == ChatKind.channel && online)
                    SimilarButton(chat),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                sliver: SliverList.list(
                  children: [
                    if (songs.isNotEmpty) ...[
                      PlayButtons(
                        onPlay: () => _play(0, shuffled: false),
                        onShuffle: () => _play(
                          Random().nextInt(songs.length),
                          shuffled: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (!_profile) _joinButton(online),
                    if (_songs.loaded && songs.isEmpty && !_songs.ended)
                      LookFurther(_songs)
                    else if (_songs.loaded && songs.isEmpty)
                      Hint(
                        _profile
                            ? 'There is no music on this profile.'
                            : 'There are no songs here. Telegram lists no music files '
                                  'in this chat.',
                      ),
                    if (_songs.problem case final problem?) ...[
                      Hint(why(problem)),
                      TextButton(
                        onPressed: _songs.more,
                        child: const Text('Try again'),
                      ),
                    ],
                  ],
                ),
              ),
              if (!_songs.loaded && _songs.problem == null)
                const SliverToBoxAdapter(child: EmptyLines(moving: true)),
              SliverPrototypeExtentList.builder(
                prototypeItem: songRowSize,
                itemCount: songs.length,
                itemBuilder: (context, i) {
                  if (i >= songs.length - 40 && _songs.problem == null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) unawaited(_songs.more());
                    });
                  }
                  return SongRow(songs[i], onTap: () => _play(i));
                },
              ),
              const SliverToBoxAdapter(child: EndRoom()),
            ],
          );
        },
      ),
    );
  }

  Widget _joinButton(bool online) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
    onPressed: online && !_joining && _joined == null ? _join : null,
    icon: Icon(
      _joined == null ? Icons.add_rounded : Icons.check_rounded,
      size: 22,
    ),
    label: Text(switch (_joined) {
      Joined.yes => 'Joined',
      Joined.asked => 'Asked to join',
      _ => chat.kind == ChatKind.channel ? 'Join channel' : 'Join group',
    }),
  );
}
