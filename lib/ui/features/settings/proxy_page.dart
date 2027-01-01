import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/features/settings/proxy_list.dart';

class ProxyPage extends ConsumerWidget {
  const ProxyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(sessionProvider);
    final look = context.look;
    final online = now.online;
    final proxy = now.proxy;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Connection',
          style: TextStyle(fontWeight: heavy, fontSize: 24),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        children: [
          Icon(
            !online
                ? Icons.cloud_off_rounded
                : proxy == null
                ? Icons.public_rounded
                : Icons.verified_user_outlined,
            size: 84,
            color: online ? look.accent : look.muted,
          ),
          const SizedBox(height: 10),
          Text(
            online
                ? 'Connected'
                : now.connected
                ? now.status
                : 'Not connected',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: heavy),
          ),
          Text(
            [
              proxy == null ? 'Without a proxy' : proxy.host,
              if (online) now.status,
            ].join(', '),
            textAlign: TextAlign.center,
            style: TextStyle(color: look.muted, fontSize: 15),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 4,
            child: now.busy ? const LinearProgressIndicator() : null,
          ),
          const SizedBox(height: 8),
          const ProxyList(),
          const SizedBox(height: 12),
          RowGroup(
            children: [
              GroupRow(
                icon: Icons.receipt_long_outlined,
                title: 'Connection log',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const LogPage()),
                ),
              ),
            ],
          ),
          const EndRoom(),
        ],
      ),
    );
  }
}

/// What went wrong with the connection, to send to someone who can help.
class LogPage extends ConsumerStatefulWidget {
  const LogPage({super.key});
  @override
  ConsumerState<LogPage> createState() => _LogPageState();
}

class _LogPageState extends ConsumerState<LogPage> {
  late final _log = ref.read(eventLogProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_log.load());
  }

  Future<void> _copy() async {
    await _log.load();
    await Clipboard.setData(ClipboardData(text: _log.lines.join('\n')));
    if (mounted) say(context, 'Log copied');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _log,
    builder: (context, _) {
      final lines = _log.lines;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            'Connection log',
            style: TextStyle(fontWeight: heavy, fontSize: 24),
          ),
          actions: [
            IconButton(
              tooltip: 'Copy',
              onPressed: lines.isEmpty ? null : _copy,
              icon: const Icon(Icons.copy_rounded),
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          itemCount: lines.length + 2,
          itemBuilder: (context, i) => switch (i) {
            0 => Hint(
              lines.isEmpty
                  ? 'Nothing went wrong yet.'
                  : 'Only times, kinds of requests and error codes. Your chats, songs and proxies are not in it, and it stays on this phone until you copy it.',
            ),
            _ when i > lines.length => const EndRoom(),
            _ => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                lines[lines.length - i],
                style: TextStyle(fontSize: 13, color: context.look.text),
              ),
            ),
          },
        ),
      );
    },
  );
}
