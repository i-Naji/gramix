import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/event_log.dart';

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gramix-log-');
  });
  tearDown(() => folder.delete(recursive: true));

  File file() => File('${folder.path}/cache/log.txt');
  EventLog open() =>
      EventLog(() async => file(), calm: const Duration(milliseconds: 10));
  List<String> said(EventLog log) => [
    for (final l in log.lines) l.substring(21),
  ];

  test('notes what failed or took long, and nothing else', () {
    final log = open();
    addTearDown(log.dispose);
    const quick = Duration(milliseconds: 80), long = Duration(seconds: 7);
    log
      ..request('getChat', quick)
      ..request('loadChats', quick, code: 404)
      ..request('getMessage', quick, code: 404)
      ..request('getMessage', quick, code: 404)
      ..request('downloadFile', long)
      ..request('getChat', long * 5, lost: 'no answer');
    expect(said(log), [
      'getMessage, error 404  ×2',
      'downloadFile, 7.0 s',
      'getChat, no answer, 35.0 s',
    ]);
  });

  test('is kept for the next start, and only the newest', () async {
    final log = open();
    for (var i = 0; i < EventLog.most + 50; i++) {
      log.add('event $i');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    log.dispose();
    final next = open()..add('opens');
    addTearDown(next.dispose);
    await next.load();
    expect(next.lines, hasLength(EventLog.most));
    expect(said(next).first, 'event 51');
    expect(said(next).sublist(EventLog.most - 2), ['event 449', 'opens']);
  });

  test('what was saved stays when it can not be read at first', () async {
    final old = open()..add('opens');
    await old.save();
    old.dispose();
    var broken = true;
    final log = EventLog(
      () async => broken ? throw const FileSystemException() : file(),
      calm: const Duration(hours: 1),
    )..add('no answer');
    addTearDown(log.dispose);
    await log.save();
    expect(await file().readAsLines(), hasLength(1));
    broken = false;
    await log.save();
    expect(said(log), ['opens', 'no answer']);
    expect(await file().readAsLines(), log.lines);
  });

  test('what was cleared never comes back', () async {
    final old = open()..add('of the last account');
    await old.save();
    old.dispose();
    var broken = true;
    final log = EventLog(
      () async => broken ? throw const FileSystemException() : file(),
      calm: const Duration(hours: 1),
    );
    addTearDown(log.dispose);
    await log.clear();
    broken = false;
    log.add('opens');
    await log.save();
    expect(said(log), ['opens']);
    expect(await file().readAsLines(), log.lines);
    File('${file().path}.new').writeAsStringSync('half');
    await log.clear();
    expect(file().parent.listSync(), isEmpty);
  });

  test('a line that was cut off does not cost the others', () async {
    await file().create(recursive: true);
    final line = '2027-01-01 15:07:42  getChat, error 400  ×2\n'.codeUnits;
    await file().writeAsBytes([
      ...line,
      ...'2027-01-01 15:07:43  x'.codeUnits,
      0xC3,
    ]);
    final log = open();
    addTearDown(log.dispose);
    await log.load();
    expect(log.lines, hasLength(2));
  });

  test('can be cleared', () async {
    final log = open()..add('opens');
    addTearDown(log.dispose);
    await log.save();
    expect(file().existsSync(), isTrue);
    await log.clear();
    expect(log.lines, isEmpty);
    expect(file().existsSync(), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(file().existsSync(), isFalse);
    log.add('opens');
    expect(said(log), ['opens']);
  });
}
