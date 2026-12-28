import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../services/segmentation_engine.dart';

/// The engine that finds objects in pictures on this device.
final segmentationEngineProvider = Provider<SegmentationEngine>((ref) {
  return SegmentationEngine.forPlatform(defaultTargetPlatform);
});
