import 'package:flutter/material.dart';

import '../models/book_model.dart';
import '../repositories/epub_repository.dart';
import '../services/directory_selector.dart';
import 'image_viewer_screen.dart';

/// Hero tag shared by a grid cell and the viewer page of the same picture.
String imageHeroTag(int index) => 'image-hero-$index';

/// Route that opens the full-screen viewer (Motion board durations/curves).
Route<void> imageViewerRoute(
  BuildContext context, {
  required List<BookImage> images,
  required int initialIndex,
  required DirectorySelector directorySelector,
  required EpubRepository repository,
  ValueChanged<int>? onIndexChanged,
}) {
  final instant = MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: instant
        ? Duration.zero
        : const Duration(milliseconds: 400),
    reverseTransitionDuration: instant
        ? Duration.zero
        : const Duration(milliseconds: 200),
    pageBuilder: (context, animation, secondaryAnimation) => ImageViewerScreen(
      images: images,
      initialIndex: initialIndex,
      directorySelector: directorySelector,
      repository: repository,
      onIndexChanged: onIndexChanged,
    ),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Easing.emphasizedDecelerate,
            reverseCurve: Easing.emphasizedAccelerate,
          ),
          child: child,
        ),
  );
}
