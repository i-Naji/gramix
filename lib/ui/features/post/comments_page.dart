import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/find/found.dart';

/// The comments under a song's post.
class CommentsPage extends ConsumerStatefulWidget {
  const CommentsPage(this.song, {super.key});
  final Song song;
  @override
  ConsumerState<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends ConsumerState<CommentsPage> {
  final _text = TextEditingController();
  final _comments = <Comment>[];
  int _next = 0;
  bool _loading = false, _loaded = false, _sending = false;
  Object? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_more());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _more() async {
    if (_loading || _loaded && _next == 0) return;
    final ask = ref.read(askProvider);
    _loading = true;
    try {
      if (ask == null) throw const NoConnection('You are not connected.');
      final page = await comments(ask, widget.song, from: _next);
      final had = {for (final comment in _comments) comment.id};
      _comments.addAll(page.comments.where((c) => had.add(c.id)));
      _next = page.next;
      _loaded = true;
      _problem = null;
    } catch (error) {
      _problem = error;
    }
    _loading = false;
    if (mounted) setState(() {});
  }

  Future<void> _send() async {
    final client = ref.read(sessionProvider.notifier).client;
    final text = _text.text.trim();
    if (client == null || text.isEmpty || _sending) return;
    setState(() => _sending = true);
    Comment? mine;
    var shown = false;
    void show() {
      if (!mounted || shown) return;
      shown = true;
      setState(() {
        _comments.insert(0, mine!);
        _sending = false;
      });
      _text.clear();
    }

    try {
      await delivered(
        client.messageUpdates,
        () async {
          final (:sent, :comment) = await writeComment(
            client.call,
            widget.song,
            text,
          );
          mine = comment;
          return sent;
        },
        onSlow: () {
          if (!mounted) return;
          show();
          say(
            context,
            'Still on its way. The connection is slow.',
            icon: Icons.schedule_rounded,
          );
        },
      );
      show();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _comments.remove(mine);
        if (!shown) _sending = false;
      });
      if (_text.text.isEmpty) _text.text = text;
      say(context, why(error), wrong: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Comments')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(child: _list()),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    readOnly: _sending,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 4096,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          required maxLength,
                        }) => null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Write a comment',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Send',
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.send_rounded, color: context.look.accent),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _list() {
    if (_problem case final problem? when _comments.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hint(why(problem)),
            TextButton(onPressed: _more, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    if (_comments.isEmpty) {
      return const Center(child: Hint('Nobody wrote anything yet.'));
    }
    return ListView.builder(
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _comments.length + (_problem == null ? 0 : 1),
      itemBuilder: (_, i) {
        if (i == _comments.length) {
          return Center(
            child: TextButton(
              onPressed: () {
                setState(() => _problem = null);
                unawaited(_more());
              },
              child: const Text('Older comments didn\'t load. Try again'),
            ),
          );
        }
        if (i >= _comments.length - 10 && _problem == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_more());
          });
        }
        return _Said(_comments[i]);
      },
    );
  }
}

class _Said extends StatelessWidget {
  const _Said(this.comment);
  final Comment comment;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChatArt(comment.from, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Line.title(
                      comment.mine ? 'You' : comment.from.title,
                      size: 14,
                      color: comment.mine ? context.look.accent : null,
                    ),
                  ),
                  if (comment.date > 0) Line(day(comment.date), size: 12),
                ],
              ),
              Text(
                drawable(comment.text),
                textDirection: directionOf(comment.text),
                style: const TextStyle(fontSize: 15, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
