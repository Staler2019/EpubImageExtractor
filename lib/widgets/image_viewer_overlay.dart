import 'package:flutter/material.dart';

import '../models/book_model.dart';
import '../repositories/epub_repository.dart';
import '../screens/image_viewer_screen.dart';
import '../services/directory_selector.dart';
import '../services/segmentation_engine.dart';
import 'hero_flight.dart';
import 'image_grid.dart';

/// Full-screen viewer layer drawn over the whole page while [shownIndex] is
/// set: fades in over 400 ms, fades out over 200 ms (Motion board). With a
/// [gridProbe] whose cell is on screen, the picture flies from that cell on
/// open and back into the current picture's cell on close.
///
/// The shown index lives in the parent. Closing reports [onClose] at once and
/// keeps the picture on screen until the fade-out ends; taps are blocked
/// meanwhile, on the viewer and on whatever lies under it.
class ImageViewerOverlay extends StatefulWidget {
  /// Creates the overlay.
  const ImageViewerOverlay({
    super.key,
    required this.images,
    required this.shownIndex,
    required this.onIndexChanged,
    required this.onClose,
    this.repository = const EpubRepository(),
    this.directorySelector = const FilePickerDirectorySelector(),
    this.gridProbe,
    this.segmentationEngine = const UnsupportedSegmentationEngine(),
    this.bookTitle = '',
  });

  /// Pictures the viewer pages through.
  final List<BookImage> images;

  /// The book the pictures come from, which names their saved folder.
  final String bookTitle;

  /// Index of the shown picture, or null when nothing is shown.
  final int? shownIndex;

  /// Called on every picture change inside the viewer.
  final ValueChanged<int> onIndexChanged;

  /// Called once when the viewer starts to close.
  final VoidCallback onClose;

  /// Repository used for single-image save operations.
  final EpubRepository repository;

  /// Selector to choose the directory when saving a single image.
  final DirectorySelector directorySelector;

  /// The gallery under the layer: the picture flies from and back into its
  /// cell. Without it, or while the cell is not on screen, the layer only
  /// fades.
  final ImageGridProbe? gridProbe;

  /// Finds the object under a long press in the viewer.
  final SegmentationEngine segmentationEngine;

  @override
  State<ImageViewerOverlay> createState() => _ImageViewerOverlayState();
}

class _ImageViewerOverlayState extends State<ImageViewerOverlay>
    with SingleTickerProviderStateMixin {
  static const _openDuration = Duration(milliseconds: 400);
  static const _closeDuration = Duration(milliseconds: 200);

  late final AnimationController _controller;
  late final Animation<double> _fade;

  /// Index on screen; stays set through the fade-out.
  int? _index;

  /// Reports where the viewer draws its current picture, for the flight.
  final _pictureProbe = ViewerPictureProbe();

  /// Whether the running open or close flies the picture; set as it starts.
  bool _flying = false;

  bool _canFly(int index) =>
      widget.gridProbe?.cellRect(index) != null &&
      !MediaQuery.disableAnimationsOf(context);

  bool get _reversing => _controller.status == AnimationStatus.reverse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_onStatus);
    _fade = CurvedAnimation(
      parent: _controller,
      curve: Easing.emphasizedDecelerate,
      reverseCurve: Easing.emphasizedAccelerate,
    );
    final shown = widget.shownIndex;
    if (shown != null) {
      _index = shown;
      _controller.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final instant = MediaQuery.disableAnimationsOf(context);
    _controller.duration = instant ? Duration.zero : _openDuration;
    _controller.reverseDuration = instant ? Duration.zero : _closeDuration;
  }

  @override
  void didUpdateWidget(ImageViewerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reversing) return;
    final was = oldWidget.shownIndex;
    final now = widget.shownIndex;
    if (was == null && now != null) {
      _index = now;
      _flying = _canFly(now);
      _controller.forward(from: 0);
    } else if (was != null && now != null) {
      _index = now;
    } else if (was != null && now == null) {
      _index = null;
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed) {
      if (_index != null) setState(() => _index = null);
    } else {
      // Rebuild so the tap blocker follows the direction.
      setState(() {});
    }
  }

  void _close() {
    if (_reversing) return;
    final index = _index;
    _flying = index != null && _canFly(index);
    widget.onClose();
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final index = _index;
    if (index == null) return const SizedBox.shrink();
    final gridProbe = widget.gridProbe;
    final flying = gridProbe != null && _flying && _controller.isAnimating;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_pictureProbe.handleBack()) _close();
      },
      child: AbsorbPointer(
        absorbing: _reversing,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: _fade,
              child: ImageViewerScreen(
                images: widget.images,
                initialIndex: index,
                directorySelector: widget.directorySelector,
                repository: widget.repository,
                probe: _pictureProbe,
                hidePicture: flying,
                segmentationEngine: widget.segmentationEngine,
                bookTitle: widget.bookTitle,
                onIndexChanged: (i) {
                  _index = i;
                  widget.onIndexChanged(i);
                },
                onClose: _close,
              ),
            ),
            if (flying)
              Positioned.fill(
                child: IgnorePointer(
                  child: HeroFlight(
                    image: gridProbe.thumbnail(index),
                    progress: _fade,
                    cell: () => gridProbe.cellRect(_index ?? index),
                    shown: _pictureProbe.pictureRect,
                    area: _pictureProbe.areaRect,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
