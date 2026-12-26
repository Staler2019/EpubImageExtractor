import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A real [w] x [h] PNG, drawn with a [ui.PictureRecorder] and encoded under
/// [WidgetTester.runAsync] (the engine's encoder needs real async).
Future<Uint8List> makePng(WidgetTester tester, int w, int h) async {
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFF3366CC),
    );
    final image = await recorder.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

/// Decodes each of [providers] into the image cache so a later resolve is a
/// synchronous hit, then pumps one frame.
Future<void> precacheThumbnails(
  WidgetTester tester,
  BuildContext context,
  List<ImageProvider> providers,
) async {
  await tester.runAsync(() async {
    for (final p in providers) {
      await precacheImage(p, context);
    }
  });
  await tester.pump();
}

/// [global] in the flight painter's own coordinates, the space the `paints`
/// matcher records its canvas calls in.
Rect toFlightLocal(WidgetTester tester, Rect global) =>
    global.shift(-tester.getTopLeft(find.byKey(const Key('hero-flight'))));
