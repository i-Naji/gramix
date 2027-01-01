import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/upkeep.dart';

void main() {
  late bool receiving;
  late int resumed, dialled;
  late String connection;
  late Set<String>? networks;
  late Receiver receiver;
  Completer<void>? resuming;

  Upkeep upkeep({Duration patience = const Duration(hours: 1)}) => Upkeep(
    receiver: receiver,
    connection: () => connection,
    redial: () async => dialled++,
    networks: () async => networks ?? (throw Exception('not allowed')),
    patience: patience,
  );

  setUp(() {
    receiving = true;
    resumed = dialled = 0;
    connection = 'connectionStateReady';
    networks = {'wlan0 10.0.0.2'};
    resuming = null;
    receiver = Receiver(
      on: () => receiving,
      start: () async {
        resumed++;
        await resuming?.future;
        receiving = true;
      },
      patience: const Duration(milliseconds: 50),
    );
  });

  test('receives again, but only once at a time', () async {
    final keep = upkeep();
    await keep.look();
    expect(resumed, 0);
    receiving = false;
    final gate = resuming = Completer<void>();
    // Another client of the same engine.
    final all = [keep.look(), upkeep().look(), receiver.listen()];
    await pumpEventQueue();
    expect(resumed, 1);
    gate.complete();
    await Future.wait(all);
    await keep.look();
    expect((resumed, dialled), (1, 0));
    receiving = false;
    await receiver.listen();
    expect(resumed, 2);
  });

  test('a start that hangs holds up nobody, and stays the only one', () async {
    final keep = upkeep();
    receiving = false;
    final gate = resuming = Completer<void>();
    await expectLater(receiver.listen(), throwsA(isA<TimeoutException>()));
    await keep.look();
    await keep.look();
    expect(resumed, 1);
    gate.complete();
    await pumpEventQueue();
    await keep.look();
    expect((receiving, resumed), (true, 1));
  });

  test('a failed try does not stop the next one', () async {
    final keep = upkeep();
    receiving = false;
    final gate = resuming = Completer<void>();
    final first = keep.look();
    gate.completeError(StateError('no'));
    await first;
    expect(receiving, isFalse);
    resuming = null;
    await keep.look();
    expect((receiving, resumed), (true, 2));
  });

  test('connects again in another network', () async {
    final keep = upkeep()..routed = true;
    await keep.look();
    await keep.look();
    expect(dialled, 0);
    networks = {'rmnet0 10.1.0.2'};
    await keep.look();
    await keep.look();
    expect(dialled, 1);
    // A VPN came up.
    networks = {...?networks, 'tun0 172.19.0.1'};
    await keep.look();
    expect(dialled, 2);
    networks = {};
    await keep.look();
    expect(dialled, 2);
    networks = {'wlan0 10.0.0.2'};
    await keep.look();
    expect(dialled, 3);
  });

  test(
    'an address that comes and goes does not connect all the time',
    () async {
      final keep = upkeep()..routed = true;
      await keep.look();
      for (var i = 0; i < 40; i++) {
        networks = {'wlan0 10.0.0.2', if (i.isEven) 'awdl0 169.254.0.7'};
        await keep.look();
      }
      expect(dialled, 5);
      // But leaving that network always does.
      networks = {'rmnet0 10.1.0.2'};
      await keep.look();
      expect(dialled, 6);
      networks = {};
      await keep.look();
      networks = {'rmnet0 10.1.0.2'};
      await keep.look();
      expect(dialled, 7);
    },
  );

  test('starts over also when the networks are not told', () async {
    final keep = upkeep(patience: const Duration(milliseconds: 30))
      ..routed = true;
    networks = null;
    await keep.look();
    await keep.look();
    connection = 'connectionStateConnecting';
    await keep.look();
    expect(dialled, 0);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await keep.look();
    expect(dialled, 1);
  });

  test(
    'starts over when connecting takes too long, ever more slowly',
    () async {
      final keep = upkeep(patience: const Duration(milliseconds: 100))
        ..routed = true;
      Future<void> after(int ms) async {
        await Future<void>.delayed(Duration(milliseconds: ms));
        await keep.look();
      }

      await after(150);
      expect(dialled, 0);
      connection = 'connectionStateConnecting';
      await after(0);
      expect(dialled, 0);
      await after(120);
      expect(dialled, 1);
      connection = 'connectionStateConnectingToProxy';
      await after(120);
      expect(dialled, 1);
      await after(120);
      expect(dialled, 2);
      connection = 'connectionStateReady';
      await after(0);
      connection = 'connectionStateConnecting';
      await after(0);
      await after(120);
      expect(dialled, 3);
    },
  );

  test(
    'never goes online before the proxy is set, or without a network',
    () async {
      final keep = upkeep(patience: Duration.zero);
      connection = 'connectionStateConnecting';
      await keep.look();
      networks = {'tun0 172.19.0.1'};
      await keep.look();
      expect(dialled, 0);
      keep.routed = true;
      networks = {};
      await keep.look();
      expect(dialled, 0);
      networks = {'tun0 172.19.0.1'};
      await keep.look();
      expect(dialled, 1);
      keep.stop();
      await keep.look();
      expect(dialled, 1);
    },
  );

  test('the network is off and on again in one go', () {
    final sent = <Object?>[];
    unawaited(
      redial((r) {
        sent.add((r['type'] as Json)['@type']);
        return Completer<Json>().future;
      }),
    );
    expect(sent, ['networkTypeNone', 'networkTypeOther']);
  });
}
