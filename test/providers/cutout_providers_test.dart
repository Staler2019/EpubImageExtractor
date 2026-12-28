import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/providers/cutout_providers.dart';
import 'package:epud_image_extractor/services/segmentation_engine.dart';

void main() {
  test('the engine follows the platform and is kept', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final engine = container.read(segmentationEngineProvider);
    expect(engine, isA<MethodChannelSegmentationEngine>());
    expect(container.read(segmentationEngineProvider), same(engine));
  });
}
