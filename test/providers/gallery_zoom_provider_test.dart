import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/providers/gallery_zoom_provider.dart';

Future<ProviderContainer> _load() async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(galleryZoomLevelProvider);
  // Let the load microtask and the prefs future finish.
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('gallery zoom', () {
    test('(a) no stored value → level 0', () async {
      SharedPreferences.setMockInitialValues({});
      final container = await _load();
      expect(container.read(galleryZoomLevelProvider), 0);
    });

    test('(b) a stored level is loaded', () async {
      SharedPreferences.setMockInitialValues({'gallery_zoom_level': 2});
      final container = await _load();
      expect(container.read(galleryZoomLevelProvider), 2);
    });

    test('(c) setLevel sets the state, saves it and clamps', () async {
      SharedPreferences.setMockInitialValues({});
      final container = await _load();
      final notifier = container.read(galleryZoomLevelProvider.notifier);
      await notifier.setLevel(1);
      expect(container.read(galleryZoomLevelProvider), 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('gallery_zoom_level'), 1);
      await notifier.setLevel(9);
      expect(container.read(galleryZoomLevelProvider), 2);
      expect(prefs.getInt('gallery_zoom_level'), 2);
    });

    test('(d) a stored level out of range → level 0', () async {
      SharedPreferences.setMockInitialValues({'gallery_zoom_level': 5});
      final container = await _load();
      expect(container.read(galleryZoomLevelProvider), 0);
    });
  });
}
