/// Horizontal layout of the tablet split view while it opens and closes.
///
/// Pure value type: the sidebar slides out to the left, the gallery narrows
/// to [openGalleryWidth] and the picture pane takes the rest. The pane keeps
/// one width at every progress so it lays out once, at its final size.
class SplitViewGeometry {
  const SplitViewGeometry._({
    required this.sidebarWidth,
    required this.galleryWidth,
    required this.paneLeft,
    required this.paneWidth,
  });

  /// Width of the gallery once the split view is fully open.
  static const double openGalleryWidth = 420;

  /// Width of each vertical divider.
  static const double divider = 1;

  /// Sidebar plus its divider, shrinking to 0 as it slides out.
  final double sidebarWidth;

  /// Width of the gallery column.
  final double galleryWidth;

  /// Left edge of the picture pane.
  final double paneLeft;

  /// Width of the picture pane (constant).
  final double paneWidth;

  /// Computes the layout for [openProgress] (clamped to 0..1) in a row of
  /// [totalWidth] whose sidebar is [sidebarWidth] wide.
  factory SplitViewGeometry.compute({
    required double totalWidth,
    required double sidebarWidth,
    required double openProgress,
  }) {
    final o = openProgress.clamp(0.0, 1.0);
    final sidebar = (sidebarWidth + divider) * (1 - o);
    final closedGallery = totalWidth - sidebarWidth - divider;
    final gallery = closedGallery + (openGalleryWidth - closedGallery) * o;
    return SplitViewGeometry._(
      sidebarWidth: sidebar,
      galleryWidth: gallery,
      paneLeft: sidebar + gallery + divider,
      paneWidth: totalWidth - openGalleryWidth - divider,
    );
  }
}
