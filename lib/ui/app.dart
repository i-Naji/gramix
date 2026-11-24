import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/ui/core/theme.dart';

class Gramix extends ConsumerWidget {
  const Gramix({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Gramix',
    debugShowCheckedModeBanner: false,
    theme: gramixTheme(Brightness.light),
    darkTheme: gramixTheme(),
    home: const Scaffold(body: Center(child: Text('Gramix'))),
  );
}
