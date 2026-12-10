import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/features/login/proxy_scanner.dart';
import 'package:zxing2/qrcode.dart' as zx;

const link = 'tg://proxy?server=proxy.example.org&port=443&secret=dd00112233';

/// A picture with the code in it, turned by [angle].
Grey draw({
  int width = 640,
  int height = 480,
  int stride = 640,
  double module = 7,
  double angle = 0,
  int dark = 20,
  int light = 230,
  int noise = 0,
}) {
  final code = zx.Encoder.encode(link, zx.ErrorCorrectionLevel.m).matrix!;
  final random = Random(1);
  final bytes = Uint8List(stride * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final a = x - width / 2, b = y - height / 2;
      final u = (a * cos(angle) + b * sin(angle)) / module + code.width / 2;
      final v = (b * cos(angle) - a * sin(angle)) / module + code.height / 2;
      final on =
          u >= 0 &&
          v >= 0 &&
          u < code.width &&
          v < code.height &&
          code.get(u.floor(), v.floor()) == 1;
      final value =
          (on ? dark : light) + (noise == 0 ? 0 : random.nextInt(noise));
      bytes[y * stride + x] = value.clamp(0, 255);
    }
  }
  return (bytes: bytes, width: width, height: height, stride: stride);
}

void main() {
  test('reads a code', () => expect(readQr(draw()), link));

  test('reads a frame with bytes after each row', () {
    final (:bytes, :width, :height, :stride) = draw(stride: 704);
    // Android leaves them out after the last row.
    final end = stride * (height - 1) + width;
    expect(
      readQr((
        bytes: Uint8List.sublistView(bytes, 0, end),
        width: width,
        height: height,
        stride: stride,
      )),
      link,
    );
  });

  test('reads a code that is turned', () {
    for (final angle in [.2, pi / 2, pi, 4.0]) {
      expect(readQr(draw(angle: angle)), link, reason: '$angle');
    }
  });

  test('reads a light code on a dark ground', () {
    expect(readQr(draw(dark: 235, light: 25)), link);
  });

  test('reads a pale and noisy code', () {
    expect(readQr(draw(dark: 90, light: 150, noise: 25)), link);
  });

  test('finds nothing in a picture without a code', () {
    final random = Random(3);
    final bytes = Uint8List.fromList([
      for (var i = 0; i < 640 * 480; i++) random.nextInt(256),
    ]);
    expect(
      readQr((bytes: bytes, width: 640, height: 480, stride: 640)),
      isNull,
    );
    expect(
      readQr((bytes: Uint8List(4), width: 2, height: 2, stride: 2)),
      isNull,
    );
  });

  test('sees through the clear parts of a picture', () {
    final code = draw(module: 9);
    final rgba = Uint8List(code.bytes.length * 4);
    for (final (i, value) in code.bytes.indexed) {
      // Black on nothing, as many apps save it.
      if (value < 128) rgba[i * 4 + 3] = 255;
    }
    expect(readQr(greyOf(rgba, 640, 480)), link);
  });

  testWidgets('says so when the camera is not allowed', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/camera'),
      (_) => throw PlatformException(code: 'CameraAccessDenied'),
    );
    await tester.pumpWidget(const MaterialApp(home: ProxyScanner()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Camera unavailable'), findsOneWidget);
  });
}
