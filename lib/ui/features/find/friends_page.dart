import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/find/far_page.dart';
import 'package:gramix/ui/features/find/found.dart';

/// Contacts with music on their profile.
class FriendsPage extends ConsumerStatefulWidget {
  const FriendsPage({super.key});
  @override
  ConsumerState<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends ConsumerState<FriendsPage> {
  final _friends = <Chat>[];
  StreamSubscription<Chat>? _looking;
  bool _done = false;
  Object? _problem;

  @override
  void initState() {
    super.initState();
    final ask = ref.read(askProvider);
    if (ask == null) {
      _problem = const NoConnection('You are not connected.');
      return;
    }
    _looking = friendsWithSongs(ask).listen(
      (friend) => setState(() => _friends.add(friend)),
      onError: (Object error) => setState(() => _problem = error),
      onDone: () => setState(() => _done = true),
    );
  }

  @override
  void dispose() {
    unawaited(_looking?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Friends\' music')),
    body: ListView.builder(
      itemCount: _friends.length + 1,
      itemBuilder: (context, i) {
        if (i == _friends.length) return _end();
        final friend = _friends[i];
        return InkWell(
          onTap: () => openFar(context, friend),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ChatArt(friend, size: 54),
                const SizedBox(width: 16),
                Expanded(child: Line.title(friend.title, size: 16)),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _end() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: switch (_problem) {
      final problem? => Hint(why(problem)),
      _ when !_done => const Row(
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 14),
          Expanded(child: Hint('Looking at the profiles of your contacts')),
        ],
      ),
      _ when _friends.isEmpty => const Hint(
        'None of your contacts has music on their profile.',
      ),
      _ => const SizedBox.shrink(),
    },
  );
}
