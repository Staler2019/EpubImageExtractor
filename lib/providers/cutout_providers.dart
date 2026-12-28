import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../models/segmentation_consent.dart';
import '../services/segmentation_engine.dart';

/// The engine that finds objects in pictures on this device.
final segmentationEngineProvider = Provider<SegmentationEngine>((ref) {
  return SegmentationEngine.forPlatform(defaultTargetPlatform);
});

/// Whether the engine sends something that the user can read about, and
/// consent to.
final cutoutNeedsConsentProvider = FutureProvider<bool>((ref) async {
  final consent = await ref.watch(segmentationEngineProvider).consent();
  return consent != SegmentationConsent.notNeeded;
});
