import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:zxing2/qrcode.dart' as zx;

/// A picture with one byte for each pixel. Rows start every [stride] bytes.
typedef Grey = ({Uint8List bytes, int width, int height, int stride});

/// The text of the QR code in a picture, or null.
String? readQr(Grey picture) {
  final (:bytes, :width, :height, :stride) = picture;
  final source = zx.RGBLuminanceSource.crop(
    Int8List.sublistView(bytes),
    stride,
    height,
    0,
    0,
    width,
    height,
  );
  for (final look in [source, zx.InvertedLuminanceSource(source)]) {
    // The first copes with shadows, the second with noise.
    for (final black in [
      zx.HybridBinarizer(look),
      zx.GlobalHistogramBinarizer(look),
    ]) {
      try {
        return zx.QRCodeReader().decode(zx.BinaryBitmap(black)).text;
      } catch (_) {
        // It throws when it finds nothing.
      }
    }
  }
  return null;
}

/// Clear parts become white. The colors are already multiplied with the alpha.
Grey greyOf(Uint8List rgba, int width, int height) {
  final bytes = Uint8List(width * height);
  for (var i = 0, at = 0; i < bytes.length; i++, at += 4) {
    final sum = rgba[at] + 2 * rgba[at + 1] + rgba[at + 2];
    bytes[i] = (sum >> 2) + 255 - rgba[at + 3];
  }
  return (bytes: bytes, width: width, height: height, stride: width);
}

/// The text of the QR code in an image file, or null.
Future<String?> readQrImage(String path) async {
  for (final size in [1500, 600]) {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) => w > h
          ? ui.TargetImageSize(width: w.clamp(1, size))
          : ui.TargetImageSize(height: h.clamp(1, size)),
    );
    try {
      final image = (await codec.getNextFrame()).image;
      final (width, height) = (image.width, image.height);
      final data = await image.toByteData();
      image.dispose();
      if (data == null) return null;
      final text = await compute(
        (rgba) => readQr(greyOf(rgba, width, height)),
        data.buffer.asUint8List(),
      );
      if (text != null) return text;
    } finally {
      codec.dispose();
    }
  }
  return null;
}

/// Shows the camera and closes with the text of the first QR code.
class ProxyScanner extends StatefulWidget {
  const ProxyScanner({super.key});
  @override
  State<ProxyScanner> createState() => _ProxyScannerState();
}

class _ProxyScannerState extends State<ProxyScanner>
    with WidgetsBindingObserver {
  CameraController? _camera;
  bool _failed = false, _away = false, _reading = false, _done = false;

  /// Grows whenever the camera starts or stops.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _away = true;
      _close();
      setState(() {});
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      _start();
    }
  }

  /// Opening and closing wait for each other, as two cameras at once fail.
  static Future<void> _line = Future.value();

  void _close() {
    _turn++;
    final camera = _camera;
    _camera = null;
    if (camera != null) _line = _line.then((_) => _shut(camera));
  }

  static Future<void> _shut(CameraController camera) async {
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
    } catch (_) {
      // It is closed in any case.
    }
    await camera.dispose().catchError((_) {});
  }

  void _start() {
    final turn = ++_turn;
    _line = _line.then((_) => _open(turn));
  }

  Future<void> _open(int turn) async {
    if (turn != _turn) return;
    CameraController? camera;
    try {
      final all = await availableCameras();
      camera = CameraController(
        all.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => all.first,
        ),
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (turn == _turn) await camera.startImageStream(_look);
      if (turn != _turn) return await _shut(camera);
      setState(() {
        _camera = camera;
        _failed = false;
      });
    } catch (_) {
      if (camera != null) await _shut(camera);
      if (turn == _turn) setState(() => _failed = true);
    }
  }

  Future<void> _look(CameraImage frame) async {
    if (_reading || _done) return;
    _reading = true;
    final turn = _turn;
    String? text;
    try {
      // The first plane is the brightness.
      final plane = frame.planes.first;
      text = await compute(readQr, (
        bytes: plane.bytes,
        width: frame.width,
        height: frame.height,
        stride: plane.bytesPerRow,
      ));
    } catch (_) {
      // The next picture may be better.
    } finally {
      _reading = false;
    }
    if (text == null || !mounted || _done || turn != _turn) return;
    // Someone went back already.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _done = true;
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan a proxy QR')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _failed
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Camera unavailable. Allow camera access in Settings or import a photo.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : camera == null
                  ? const SizedBox.expand()
                  : _Preview(camera),
            ),
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('You’ll review the proxy before connecting.'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture of the camera, over the whole space.
class _Preview extends StatelessWidget {
  const _Preview(this.camera);
  final CameraController camera;

  @override
  Widget build(BuildContext context) {
    final wide = camera.value.aspectRatio;
    final upright = MediaQuery.orientationOf(context) == Orientation.portrait;
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: upright ? 100 : 100 * wide,
            height: upright ? 100 * wide : 100,
            child: CameraPreview(camera),
          ),
        ),
      ),
    );
  }
}
