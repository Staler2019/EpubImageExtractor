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

  /// Creates a new ImageGrid instance
  const ImageGrid({
    super.key,
    required this.images,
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
        _cellSize = (constraints.maxWidth - _spacing * (cols - 1)) / cols;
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

  Widget _buildImageCell(BuildContext context, BookImage image, int index) {
    return Semantics(
      button: true,
      label: 'Open image ${index + 1}',
      excludeSemantics: true,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: () => _openViewer(context, index),
          child: Hero(
            tag: imageHeroTag(index),
            child: Image.memory(
              image.data,
              fit: BoxFit.cover,
              cacheWidth: widget.cacheImageWidth,
              errorBuilder: (context, error, stackTrace) {
                return const Center(
                  child: Icon(Icons.broken_image, size: 48, color: Colors.red),
                );
              },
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

  /// Jumps the grid so the cell of [index] is on screen before the close
  /// flight lands on it.
  void _ensureVisible(int index) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final rowTop = (index ~/ widget.crossAxisCount) * (_cellSize + _spacing);
    final rowBottom = rowTop + _cellSize;
    double? target;
    if (rowTop < position.pixels) {
      target = rowTop;
    } else if (rowBottom > position.pixels + position.viewportDimension) {
      target = rowBottom - position.viewportDimension;
    }
    if (target != null) {
      _scroll.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
  }
}
