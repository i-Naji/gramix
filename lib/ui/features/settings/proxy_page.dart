import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';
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
          const EndRoom(),
        ],
      ),
    );
  }
}
