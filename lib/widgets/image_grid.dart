import 'dart:math';

import 'package:flutter/material.dart';

import '../models/book_model.dart';
import '../repositories/epub_repository.dart';
import '../screens/image_viewer_route.dart';
import '../services/directory_selector.dart';

/// Widget that displays a grid of extracted images
class ImageGrid extends StatefulWidget {
  /// The list of images to display
  final List<BookImage> images;

  /// The number of columns in the grid
  final int crossAxisCount;

  /// Cache width hint for thumbnail images (pixels)
  final int cacheImageWidth;

  /// Selector to choose directory when saving a single image
  final DirectorySelector directorySelector;

  /// Repository used for single-image save operations
  final EpubRepository repository;

  /// The index of the cell marked with a ring, if any. When it changes the
  /// grid scrolls that cell into view.
  final int? selectedIndex;

  /// Called with the cell index on tap. When null a tap pushes the full-screen
  /// viewer route instead.
  final ValueChanged<int>? onOpen;

  /// Bump to scroll [selectedIndex] into view again, e.g. after the grid was
  /// resized.
  final int scrollRequest;

  /// Creates a new ImageGrid instance
  const ImageGrid({
    super.key,
    required this.images,
    this.selectedIndex,
    this.onOpen,
    this.scrollRequest = 0,
    this.crossAxisCount = 3,
    this.cacheImageWidth = 300,
    this.directorySelector = const FilePickerDirectorySelector(),
    this.repository = const EpubRepository(),
  });

  @override
  State<ImageGrid> createState() => _ImageGridState();
}

class _ImageGridState extends State<ImageGrid> {
  static const double _spacing = 2;

  final ScrollController _scroll = ScrollController();
  double _cellSize = 0;
  int _columns = 0;
  int? _lastSelected;

  @override
  void didUpdateWidget(ImageGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selectedIndex;
    if (selected == null) return;
    // A change from no selection (the split opening) does not scroll: the
    // anchor in build holds the cell in place instead.
    final old = oldWidget.selectedIndex;
    if ((old != null && selected != old) ||
        widget.scrollRequest != oldWidget.scrollRequest) {
      // Deferred: a scroll started during build would notify the desktop
      // Scrollbar, which answers with setState.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ensureVisible(selected, animate: true);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return const Center(child: Text('No images found'));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = widget.crossAxisCount;
        final cellSize = (constraints.maxWidth - _spacing * (cols - 1)) / cols;
        _anchorSelected(cellSize, cols);
        _cellSize = cellSize;
        _columns = cols;
        _lastSelected = widget.selectedIndex;
        return GridView.builder(
          controller: _scroll,
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: _spacing,
            mainAxisSpacing: _spacing,
            childAspectRatio: 1,
          ),
          itemCount: widget.images.length,
          itemBuilder: (context, index) {
            final image = widget.images[index];
            return _buildImageCell(context, image, index);
          },
        );
      },
    );
  }

  /// Keeps the selected cell at the same viewport y when the cell size or the
  /// column count changes. Runs in layout, before the GridView lays out, so
  /// the correction lands on the very frame of the change.
  void _anchorSelected(double cellSize, int cols) {
    final k = widget.selectedIndex ?? _lastSelected;
    if (k == null || _columns == 0 || !_scroll.hasClients) return;
    if (cellSize == _cellSize && cols == _columns) return;
    final position = _scroll.position;
    final y = _rowTop(k, _cellSize, _columns) - position.pixels;
    position.correctPixels(max(0, _rowTop(k, cellSize, cols) - y));
  }

  double _rowTop(int index, double cellSize, int cols) =>
      (index ~/ cols) * (cellSize + _spacing);

  Widget _buildImageCell(BuildContext context, BookImage image, int index) {
    final selected = index == widget.selectedIndex;
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Open image ${index + 1}',
      excludeSemantics: true,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Container(
          foregroundDecoration: selected
              ? BoxDecoration(
                  border: Border.all(color: colorScheme.primary, width: 3),
                )
              : null,
          child: InkWell(
            onTap: () {
              final onOpen = widget.onOpen;
              if (onOpen != null) {
                onOpen(index);
              } else {
                _openViewer(context, index);
              }
            },
            child: Hero(
              tag: imageHeroTag(index),
              child: Image.memory(
                image.data,
                fit: BoxFit.cover,
                cacheWidth: widget.cacheImageWidth,
                errorBuilder: (context, error, stackTrace) {
                  return const Center(
                    child: Icon(
                      Icons.broken_image,
                      size: 48,
                      color: Colors.red,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openViewer(BuildContext context, int index) {
    Navigator.of(context).push(
      imageViewerRoute(
        context,
        images: widget.images,
        initialIndex: index,
        directorySelector: widget.directorySelector,
        repository: widget.repository,
        onIndexChanged: _ensureVisible,
      ),
    );
  }

  /// Scrolls the grid so the cell of [index] is on screen: a jump before the
  /// close flight lands on it, or a 300 ms slide when [animate] is set.
  void _ensureVisible(int index, {bool animate = false}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final rowTop = _rowTop(index, _cellSize, _columns);
    final rowBottom = rowTop + _cellSize;
    double? target;
    if (rowTop < position.pixels) {
      target = rowTop;
    } else if (rowBottom > position.pixels + position.viewportDimension) {
      target = rowBottom - position.viewportDimension;
    }
    if (target != null) {
      final clamped = target.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        _scroll.animateTo(
          clamped,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      } else {
        _scroll.jumpTo(clamped);
      }
    }
  }
}
