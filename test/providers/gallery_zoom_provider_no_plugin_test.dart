import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/providers/gallery_zoom_provider.dart';

// This file never calls SharedPreferences.setMockInitialValues, so
// SharedPreferences.getInstance() fails with MissingPluginException.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('gallery zoom without prefs plugin', () {
    test('(e) a missing prefs plugin on load keeps level 0', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(galleryZoomLevelProvider), 0);
      await pumpEventQueue();
      expect(container.read(galleryZoomLevelProvider), 0);
    });

    test('(f) setLevel without the prefs plugin keeps the state', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(galleryZoomLevelProvider);
      await container.read(galleryZoomLevelProvider.notifier).setLevel(2);
      expect(container.read(galleryZoomLevelProvider), 2);
    });
  });
}
