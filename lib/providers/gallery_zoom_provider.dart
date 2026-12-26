import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/gallery_zoom.dart';

const _kGalleryZoomLevelKey = 'gallery_zoom_level';

/// The gallery's zoom level (an index into the screen class's column set),
/// persisted across launches. The level, not the column count, is kept, so a
/// screen-class change shows that class's count at the same level.
class GalleryZoomNotifier extends Notifier<int> {
  @override
  int build() {
    // Schedule the async prefs load without blocking the synchronous build.
    // State starts at level 0; the stored value is applied once loaded.
    Future.microtask(_load);
    return 0;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = _clampStored(prefs.getInt(_kGalleryZoomLevelKey));
    } on MissingPluginException {
      // No prefs plugin (tests, unsupported platform): keep the state.
    } on PlatformException {
      // The plugin failed: keep the state.
    }
  }

  /// Sets the level, clamped to the level range, and saves it.
  Future<void> setLevel(int level) async {
    state = level.clamp(0, galleryZoomLevelCount - 1);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kGalleryZoomLevelKey, state);
    } on MissingPluginException {
      // No prefs plugin: the level lasts for this run only.
    } on PlatformException {
      // The plugin failed: the level lasts for this run only.
    }
  }

  static int _clampStored(int? value) =>
      value == null || value < 0 || value >= galleryZoomLevelCount ? 0 : value;
}

/// The remembered gallery zoom level.
final galleryZoomLevelProvider = NotifierProvider<GalleryZoomNotifier, int>(
  GalleryZoomNotifier.new,
);
