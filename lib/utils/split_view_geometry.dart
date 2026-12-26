import 'dart:math';

/// Horizontal layout of the tablet split view while it opens and closes.
///
/// Pure value type: the sidebar slides out to the left, the gallery narrows
/// to [openGalleryWidth] and the picture pane takes the rest. The pane keeps
/// one width at every progress so it lays out once, at its final size.
///
/// Once open, the gallery can collapse: it slides out to the left, the pane
/// widens to the full width and the 48 dp handle on the divider follows the
/// pane edge, stopping at the left edge. Collapse is scaled by the open
/// progress, so it never shows while the split view is closed.
class SplitViewGeometry {
  const SplitViewGeometry._({
    required this.sidebarWidth,
    required this.galleryWidth,
    required this.paneLeft,
    required this.paneWidth,
    required this.galleryLeft,
    required this.handleLeft,
  });

  /// Width of the gallery once the split view is fully open.
  static const double openGalleryWidth = 420;

  /// Width of each vertical divider.
  static const double divider = 1;

  /// Diameter of the collapse handle.
  static const double handleSize = 48;

  /// Sidebar plus its divider, shrinking to 0 as it slides out.
  final double sidebarWidth;

  /// Width of the gallery column.
  final double galleryWidth;

  /// Left edge of the gallery column.
  final double galleryLeft;

  /// Left edge of the picture pane.
  final double paneLeft;

  /// Width of the picture pane.
  final double paneWidth;

  /// Left edge of the collapse handle (centred on the divider, never < 0).
  final double handleLeft;

  /// Whether a shown picture uses the split view on a [width] × [height]
  /// screen: at least [minWidth] wide and wider than tall. Otherwise it is
  /// shown full screen, as on a phone.
  static bool usesSplitView(
    double width,
    double height, {
    required double minWidth,
  }) => width >= minWidth && width > height;

  /// Computes the layout for [openProgress] and [collapseProgress] (both
  /// clamped to 0..1) in a row of [totalWidth] whose sidebar is
  /// [sidebarWidth] wide.
  factory SplitViewGeometry.compute({
    required double totalWidth,
    required double sidebarWidth,
    required double openProgress,
    double collapseProgress = 0,
  }) {
    final o = openProgress.clamp(0.0, 1.0);
    final k = collapseProgress.clamp(0.0, 1.0) * o;
    final sidebar = (sidebarWidth + divider) * (1 - o);
    final closedGallery = totalWidth - sidebarWidth - divider;
    final gallery = closedGallery + (openGalleryWidth - closedGallery) * o;
    const shift = openGalleryWidth + divider;
    final paneLeft = sidebar + gallery + divider - shift * k;
    return SplitViewGeometry._(
      sidebarWidth: sidebar,
      galleryWidth: gallery,
      galleryLeft: sidebar - (gallery + divider) * k,
      paneLeft: paneLeft,
      paneWidth: totalWidth - shift + shift * k,
      handleLeft: max(0.0, paneLeft - divider - handleSize / 2),
    );
  }
}
