import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Gramix extends ConsumerWidget {
  const Gramix({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => const MaterialApp(
    title: 'Gramix',
    debugShowCheckedModeBanner: false,
    home: Scaffold(body: Center(child: Text('Gramix'))),
  );
}
