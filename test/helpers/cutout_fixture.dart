import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/segmentation_consent.dart';
import 'package:epud_image_extractor/services/segmentation_engine.dart';

/// A [w] x [h] picture: red left half, green right half.
Future<ui.Image> halvesImage(int w, int h) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final left = ui.Rect.fromLTWH(0, 0, w / 2, h.toDouble());
  canvas.drawRect(left, ui.Paint()..color = const ui.Color(0xFFFF0000));
  canvas.drawRect(
    left.shift(ui.Offset(w / 2, 0)),
    ui.Paint()..color = const ui.Color(0xFF00FF00),
  );
  return recorder.endRecording().toImage(w, h);
}

/// An engine that answers with the half of the picture the last included
/// point is in, unless told otherwise.
class FakeSegmentationEngine extends SegmentationEngine {
  FakeSegmentationEngine({
    this.supported = true,
    this.traits = const EngineTraits(
      firstCut: 0.2,
      addTapCut: 0.5,
      halfWidth: 0.1,
    ),
  });

  bool supported;

  @override
  final EngineTraits traits;

  int loads = 0;
  int releases = 0;
  int width = 0;
  int height = 0;
  Uint8List? rgba;
  final List<List<SelectionPoint>> asked = [];

  /// Replaces the answer.
  FutureOr<ConfidenceMask?> Function(List<SelectionPoint> points)? answer;

  /// Thrown by [load].
  Object? loadError;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<void> load(Uint8List rgba, int width, int height) async {
    loads++;
    final e = loadError;
    if (e != null) throw e;
    this.rgba = rgba;
    this.width = width;
    this.height = height;
  }

  @override
  Future<ConfidenceMask?> segment(List<SelectionPoint> points) async {
    asked.add(points);
    final a = answer;
    return a != null ? await a(points) : half(points);
  }

  /// Sure (1.0) in the half of the last included point, 0.4 in the row above
  /// the middle of the other half, 0 elsewhere.
  ConfidenceMask half(List<SelectionPoint> points) {
    final p = points.lastWhere((p) => p.mode == PointMode.include);
    final right = p.x >= 0.5;
    final values = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final inside = (x >= width / 2) == right;
        values[y * width + x] = inside
            ? 255
            : y == height ~/ 2
            ? 102
            : 0;
      }
    }
    return ConfidenceMask(width, height, values);
  }

  @override
  Future<void> release() async => releases++;

  SegmentationConsent consentState = SegmentationConsent.notNeeded;

  /// Holds the answer of [consent] back.
  Future<void>? asking;

  int grants = 0;
  int withdrawals = 0;
  int pages = 0;

  /// Whether [grantConsent] works; may be held back.
  FutureOr<bool> granting = true;

  ConsentWithdrawal withdrawal = (saved: true, ended: true);
  bool hasBrowser = true;

  @override
  Future<SegmentationConsent> consent() async {
    await asking;
    return consentState;
  }

  @override
  Future<bool> grantConsent() async {
    grants++;
    final granted = await granting;
    if (granted) consentState = SegmentationConsent.given;
    return granted;
  }

  @override
  Future<ConsentWithdrawal> withdrawConsent() async {
    withdrawals++;
    consentState = SegmentationConsent.needed;
    return withdrawal;
  }

  @override
  Future<bool> openPrivacyPage() async {
    pages++;
    return hasBrowser;
  }
}
