import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';
import '../models/segmentation_consent.dart';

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

  /// MediaPipe's interactive segmenter (Android 9+).
  static const mediaPipe = EngineTraits(
    firstCut: 0.18,
    addTapCut: 0.5,
    halfWidth: 0.1,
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
        TargetPlatform.android => ConsentingSegmentationEngine(
          EngineTraits.mediaPipe,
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

  /// Whether the user has to agree before [load] and [segment] work; both fail
  /// with the code [noConsent] until then. Never throws.
  Future<SegmentationConsent> consent() async => SegmentationConsent.notNeeded;

  /// Records that the user agreed to the notice. Returns whether that was
  /// saved; the consent does not count otherwise. Never throws.
  Future<bool> grantConsent() async => true;

  /// Forgets the consent and ends the engine. Never throws.
  Future<ConsentWithdrawal> withdrawConsent() async =>
      (saved: true, ended: true);

  /// Opens the engine maker's privacy page. Returns whether an app took it.
  /// Never throws.
  Future<bool> openPrivacyPage() async => false;

  /// The error code of work refused for lack of consent.
  static const noConsent = 'NO_CONSENT';

  /// The error code of more points than the engine takes.
  static const tooManyPoints = 'TOO_MANY_POINTS';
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

/// The engine behind the `segmentation` channel on Android
/// (`SegmentationChannel.kt`), which reports its use to Google.
class ConsentingSegmentationEngine extends MethodChannelSegmentationEngine {
  ConsentingSegmentationEngine(super.traits);

  @override
  Future<SegmentationConsent> consent() async {
    try {
      final answer = await _channel.invokeMethod<String>('consent');
      return SegmentationConsent.values.asNameMap()[answer] ??
          SegmentationConsent.needed;
    } on MissingPluginException {
      return SegmentationConsent.notNeeded;
    } on PlatformException {
      return SegmentationConsent.needed;
    }
  }

  @override
  Future<bool> grantConsent() => _succeeds('grantConsent');

  @override
  Future<ConsentWithdrawal> withdrawConsent() async {
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>(
        'withdrawConsent',
      );
      return (saved: answer?['saved'] == true, ended: answer?['ended'] == true);
    } on PlatformException {
      return (saved: false, ended: false);
    }
  }

  @override
  Future<bool> openPrivacyPage() => _succeeds('openPrivacyPage');

  Future<bool> _succeeds(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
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
