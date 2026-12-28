import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';

const _channel = MethodChannel(
  'com.staler2019.epud_image_extractor/segmentation',
);

/// How an engine's soft mask is best cut; measured per engine.
@immutable
class EngineTraits {
  const EngineTraits({
    required this.firstCut,
    required this.addTapCut,
    required this.halfWidth,
  });

  /// Apple's iterative segmentation (macOS 27+).
  static const apple = EngineTraits(
    firstCut: 0.4,
    addTapCut: 0.4,
    halfWidth: 0.15,
  );

  /// The cut after the long press.
  final double firstCut;

  /// The cut once a further point is included.
  final double addTapCut;

  /// Half the width of the soft edge around the cut.
  final double halfWidth;
}

/// Finds the object at tapped points of one picture at a time.
abstract class SegmentationEngine {
  const SegmentationEngine();

  /// The engine for [platform]; an unsupported one where there is none.
  factory SegmentationEngine.forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.macOS => MethodChannelSegmentationEngine(
          EngineTraits.apple,
        ),
        _ => const UnsupportedSegmentationEngine(),
      };

  EngineTraits get traits;

  /// Whether this device can cut objects out. Never throws.
  Future<bool> isSupported();

  /// Makes a picture current: [rgba] holds [width] x [height] pixels.
  Future<void> load(Uint8List rgba, int width, int height);

  /// The mask of the object at [points] in the current picture, or null when
  /// the engine finds none.
  Future<ConfidenceMask?> segment(List<SelectionPoint> points);

  /// Lets go of the current picture. Never throws.
  Future<void> release();
}

/// The engine behind the `segmentation` channel (`SegmentationChannel.swift`).
class MethodChannelSegmentationEngine extends SegmentationEngine {
  MethodChannelSegmentationEngine(this.traits);

  @override
  final EngineTraits traits;

  late final Future<bool> _supported = _askSupported();

  @override
  Future<bool> isSupported() => _supported;

  Future<bool> _askSupported() async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> load(Uint8List rgba, int width, int height) =>
      _channel.invokeMethod<void>('load', {
        'rgba': rgba,
        'width': width,
        'height': height,
      });

  @override
  Future<ConfidenceMask?> segment(List<SelectionPoint> points) async {
    final answer = await _channel.invokeMapMethod<String, Object?>('segment', {
      'points': [
        for (final p in points)
          {'x': p.x, 'y': p.y, 'include': p.mode == PointMode.include},
      ],
    });
    if (answer == null) return null;
    final width = answer['width'];
    final height = answer['height'];
    final mask = answer['mask'];
    if (width is! int ||
        height is! int ||
        mask is! Uint8List ||
        width < 1 ||
        height < 1 ||
        mask.length != width * height) {
      throw PlatformException(code: 'BAD_MASK', message: 'Invalid mask');
    }
    return ConfidenceMask(width, height, mask);
  }

  @override
  Future<void> release() async {
    try {
      await _channel.invokeMethod<void>('release');
    } on MissingPluginException {
      // Nothing was loaded.
    } on PlatformException {
      // The next load replaces the picture anyway.
    }
  }
}

/// Stands in where no engine exists.
class UnsupportedSegmentationEngine extends SegmentationEngine {
  const UnsupportedSegmentationEngine();

  @override
  EngineTraits get traits => EngineTraits.apple;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> load(Uint8List rgba, int width, int height) =>
      throw UnsupportedError('No segmentation engine');

  @override
  Future<ConfidenceMask?> segment(List<SelectionPoint> points) =>
      throw UnsupportedError('No segmentation engine');

  @override
  Future<void> release() async {}
}
