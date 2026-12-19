import 'package:flutter/material.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';

/// What you can do with a list besides playing it.
Future<void> showListMenu(
  BuildContext context, {
  required String title,
  required List<MenuRow> rows,
}) async {
  final act = await showSheet<VoidCallback>(
    context,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Line.title(title, size: 20),
            ),
            for (final row in rows)
              if (!row.danger) row,
            for (final row in rows)
              if (row.danger) row,
          ],
        ),
      ),
    ),
  );
  if (context.mounted) act?.call();
}

class MenuRow extends StatelessWidget {
  const MenuRow(
    this.icon,
    this.text, {
    super.key,
    this.detail,
    this.danger = false,
    required this.onTap,
  });
  final IconData icon;
  final String text;

  final String? detail;

  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon, color: danger ? look.danger : look.accent),
      title: Line.title(text, size: 16, color: danger ? look.danger : null),
      trailing: detail == null ? null : Line(detail!, size: 14),
      onTap: () => Navigator.pop(context, onTap),
    );
  }
}
