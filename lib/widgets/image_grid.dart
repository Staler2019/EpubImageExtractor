import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/book_model.dart';
import '../repositories/epub_repository.dart';
import '../services/directory_selector.dart';
import '../utils/gallery_zoom.dart';

/// Reports where an [ImageGrid]'s cells are on screen, for the thumbnail
/// flight. One probe can serve several grids in turn: it follows the grid
/// that attached last.
class ImageGridProbe {
  _ImageGridState? _state;
  ImageGrid? _last;

  /// The global rect of the cell at [index] while its row lies inside the
  /// grid's viewport vertically (its horizontal position may be off screen),
  /// else null. Null while no grid is attached or laid out.
  Rect? cellRect(int index) => _state?._cellRect(index);

  /// The image provider the cell at [index] draws its thumbnail with, so a
  /// resolve hits the thumbnail already decoded for that cell.
  ImageProvider thumbnail(int index) {
    final grid = _state?.widget ?? _last;
    if (grid == null || index < 0 || index >= grid.images.length) {
      return MemoryImage(Uint8List(0));
    }
    return ResizeImage.resizeIfNeeded(
      grid.cacheImageWidth,
      null,
      MemoryImage(grid.images[index].data),
    );
  }

  void _attach(_ImageGridState state) {
    _state = state;
    _last = state.widget;
  }

  void _detach(_ImageGridState state) {
    if (_state != state) return;
    _last = state.widget;
    _state = null;
  }
}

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

  /// Called with the cell index on tap.
  final ValueChanged<int> onOpen;

  /// Whether [selectedIndex] is marked with a ring. When off the selection
  /// still scrolls its cell into view.
  final bool showRing;

  /// Bump to scroll [selectedIndex] into view again, e.g. after the grid was
  /// resized.
  final int scrollRequest;

  /// Reports this grid's cell rects while it is mounted.
  final ImageGridProbe? probe;

  /// The column count of each zoom level. When not empty a two-finger pinch
  /// scales the grid and snaps to a level on release; when empty the pinch
  /// is off. [crossAxisCount] stays the drawn count.
  final List<int> columnLevels;

  /// Called with the new level index when a pinch ends on a level other
  /// than the one [crossAxisCount] shows.
  final ValueChanged<int>? onLevelChanged;

  /// Creates a new ImageGrid instance
  const ImageGrid({
    super.key,
    required this.images,
    required this.onOpen,
    this.selectedIndex,
    this.showRing = true,
    this.scrollRequest = 0,
    this.probe,
    this.columnLevels = const [],
    this.onLevelChanged,
    this.crossAxisCount = 3,
    this.cacheImageWidth = 300,
    this.directorySelector = const FilePickerDirectorySelector(),
    this.repository = const EpubRepository(),
  });

  @override
  State<ImageGrid> createState() => _ImageGridState();
}

class _ImageGridState extends State<ImageGrid>
    with SingleTickerProviderStateMixin {
  static const double _spacing = 2;
  static const _settleDuration = Duration(milliseconds: 300);

  final ScrollController _scroll = ScrollController();
  double _cellSize = 0;
  int _columns = 0;
  int? _lastSelected;

  /// Pointers down on the grid, by id, at their grid-local positions.
  final Map<int, Offset> _down = {};

  /// The running two-finger pinch, if any.
  _Pinch? _pinch;

  /// The pinch transform drawn over the whole grid; identity when idle.
  final ValueNotifier<Matrix4> _pinchMatrix = ValueNotifier(Matrix4.identity());

  /// Whether the GridView refuses user scrolling (a pinch is running).
  bool _pinching = false;

  /// Set when a pinch starts; a cell tap does nothing while set. Cleared only
  /// by the next pointer down that arrives with no pointer down: the
  /// Listener's up callback runs before the tap fires on that same up event.
  bool _tapBlocked = false;

  /// A finished pinch waiting for the next layout to start its settle.
  _Pinch? _pendingSettle;

  late final _Settle _settle;

  @override
  void initState() {
    super.initState();
    _settle = _Settle(
      AnimationController(vsync: this, duration: _settleDuration),
    );
    widget.probe?._attach(this);
  }

  @override
  void didUpdateWidget(ImageGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.probe, oldWidget.probe)) {
      oldWidget.probe?._detach(this);
      widget.probe?._attach(this);
    }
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
    widget.probe?._detach(this);
    _settle.controller.dispose();
    _pinchMatrix.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return const Center(child: Text('No images found'));
    }

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = widget.crossAxisCount;
        final cellSize = (constraints.maxWidth - _spacing * (cols - 1)) / cols;
        if (!_startSettle(
          cellSize,
          cols,
          constraints.maxHeight,
          disableAnimations: disableAnimations,
        )) {
          _anchorSelected(cellSize, cols);
        }
        _cellSize = cellSize;
        _columns = cols;
        _lastSelected = widget.selectedIndex;
        final grid = GridView.builder(
          controller: _scroll,
          physics: _pinching ? const NeverScrollableScrollPhysics() : null,
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: _spacing,
            mainAxisSpacing: _spacing,
            childAspectRatio: 1,
          ),
          itemCount: widget.images.length,
          addSemanticIndexes: false,
          itemBuilder: (context, index) {
            final image = widget.images[index];
            // The semantic index sits under the settle transform, so the
            // cell's semantics rect is the drawn one.
            return _SettleCell(
              settle: _settle,
              index: index,
              child: IndexedSemantics(
                index: index,
                child: _buildImageCell(context, image, index),
              ),
            );
          },
        );
        return Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (e) => _onPointerEnd(e, cancelled: false),
          onPointerCancel: (e) => _onPointerEnd(e, cancelled: true),
          child: ClipRect(
            child: ValueListenableBuilder<Matrix4>(
              valueListenable: _pinchMatrix,
              builder: (context, matrix, child) => Transform(
                key: const Key('gallery-pinch-transform'),
                transform: matrix,
                child: child,
              ),
              child: grid,
            ),
          ),
        );
      },
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_down.isEmpty) _tapBlocked = false;
    _down[event.pointer] = event.localPosition;
    if (widget.columnLevels.isEmpty || _pinch != null || _down.length != 2) {
      return;
    }
    if (_columns == 0 || !_scroll.hasClients) return;
    final ids = _down.keys.toList();
    final a = _down[ids[0]]!;
    final b = _down[ids[1]]!;
    final distance = (a - b).distance;
    if (distance == 0) return;
    final slots = GridSlots(
      columns: _columns,
      cellSize: _cellSize,
      spacing: _spacing,
      scrollOffset: _scroll.position.pixels,
    );
    final focal = Offset.lerp(a, b, 0.5)!;
    // A new pinch replaces a running settle: the cells draw from the
    // current layout.
    _pendingSettle = null;
    _settle.clear();
    _pinch = _Pinch(
      a: ids[0],
      b: ids[1],
      startDistance: distance,
      from: slots,
      focal: focal,
      anchor: cellIndexAt(slots, focal, widget.images.length),
    );
    _tapBlocked = true;
    setState(() => _pinching = true);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_down.containsKey(event.pointer)) return;
    _down[event.pointer] = event.localPosition;
    final pinch = _pinch;
    if (pinch == null || !pinch.has(event.pointer)) return;
    final a = _down[pinch.a]!;
    final b = _down[pinch.b]!;
    final bounds = pinchScaleBounds(widget.columnLevels, widget.crossAxisCount);
    pinch.scale = ((a - b).distance / pinch.startDistance).clamp(
      bounds.min,
      bounds.max,
    );
    pinch.focal = Offset.lerp(a, b, 0.5)!;
    _pinchMatrix.value = _scaleAbout(pinch.focal, pinch.scale);
  }

  void _onPointerEnd(PointerEvent event, {required bool cancelled}) {
    _down.remove(event.pointer);
    final pinch = _pinch;
    if (pinch == null || !pinch.has(event.pointer)) return;
    _pinch = null;
    _pinchMatrix.value = Matrix4.identity();
    _pendingSettle = pinch;
    setState(() => _pinching = false);
    if (cancelled) return;
    final levels = widget.columnLevels;
    final level = snapZoomLevel(levels, widget.crossAxisCount, pinch.scale);
    if (level != levels.indexOf(widget.crossAxisCount)) {
      widget.onLevelChanged?.call(level);
    }
  }

  static Matrix4 _scaleAbout(Offset focal, double scale) =>
      Matrix4.translationValues(focal.dx, focal.dy, 0)
        ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
        ..multiply(Matrix4.translationValues(-focal.dx, -focal.dy, 0));

  /// Starts the settle of a finished pinch, if one is pending: when the
  /// column count changed, scrolls so the anchor's row keeps the height it
  /// had on release; then moves every cell from where the pinch drew it to
  /// its new slot. Runs in layout, before the GridView lays out. Returns
  /// whether a settle was pending.
  bool _startSettle(
    double cellSize,
    int cols,
    double viewportHeight, {
    required bool disableAnimations,
  }) {
    final pending = _pendingSettle;
    if (pending == null) return false;
    _pendingSettle = null;
    if (!_scroll.hasClients) return true;
    final position = _scroll.position;
    var offset = position.pixels;
    if (cols != _columns) {
      offset = anchoredScrollOffset(
        from: pending.from,
        columns: cols,
        cellSize: cellSize,
        anchor: pending.anchor,
        focal: pending.focal,
        scale: pending.scale,
        itemCount: widget.images.length,
        viewportHeight: viewportHeight,
      );
      position.correctPixels(offset);
    }
    if (disableAnimations) {
      _settle.clear();
      return true;
    }
    _settle.geometry = (
      from: pending.from,
      focal: pending.focal,
      scale: pending.scale,
      to: GridSlots(
        columns: cols,
        cellSize: cellSize,
        spacing: _spacing,
        scrollOffset: offset,
      ),
    );
    _settle.controller.forward(from: 0);
    return true;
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

  Rect? _cellRect(int index) {
    if (!mounted || index < 0 || index >= widget.images.length) return null;
    if (_columns == 0 || !_scroll.hasClients) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final position = _scroll.position;
    if (!position.hasPixels || !position.hasViewportDimension) return null;
    final top = _rowTop(index, _cellSize, _columns);
    final pixels = position.pixels;
    if (top + _cellSize <= pixels ||
        top >= pixels + position.viewportDimension) {
      return null;
    }
    final col = index % _columns;
    final origin = box.localToGlobal(
      Offset(col * (_cellSize + _spacing), top - pixels),
    );
    return origin & Size.square(_cellSize);
  }

  Widget _buildImageCell(BuildContext context, BookImage image, int index) {
    final selected = widget.showRing && index == widget.selectedIndex;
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
              if (_tapBlocked) return;
              widget.onOpen(index);
            },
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

  /// Scrolls the grid so the cell of [index] is on screen: a jump, or a
  /// 300 ms slide when [animate] is set.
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

/// A two-finger pinch on the grid: its pointers, the layout it started on,
/// and its current scale and focal (grid-local).
class _Pinch {
  _Pinch({
    required this.a,
    required this.b,
    required this.startDistance,
    required this.from,
    required this.focal,
    required this.anchor,
  });

  final int a;
  final int b;
  final double startDistance;
  final GridSlots from;
  final int anchor;
  Offset focal;
  double scale = 1;

  bool has(int pointer) => pointer == a || pointer == b;
}

/// The settle after a pinch: every cell moves from where the pinch drew it
/// ([pinchedRect] of its old slot) to its new slot. Cells read it while
/// painting, so a frame repaints them without a rebuild.
class _Settle {
  _Settle(this.controller) {
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) geometry = null;
    });
  }

  final AnimationController controller;

  ({GridSlots from, Offset focal, double scale, GridSlots to})? geometry;

  /// Ends any settle: the cells draw at their layout slots.
  void clear() {
    controller.stop();
    geometry = null;
    // Tell the cells; the value setter notifies the listeners.
    controller.value = 1;
  }

  /// The paint transform of the cell at [index], in the cell's own
  /// coordinates.
  Matrix4 transformFor(int index) {
    final g = geometry;
    if (g == null) return Matrix4.identity();
    final t = Easing.standard.transform(controller.value);
    final to = g.to.cellRect(index);
    final from = pinchedRect(g.from.cellRect(index), g.focal, g.scale);
    final now = Rect.lerp(from, to, t)!;
    final scale = to.width == 0 ? 1.0 : now.width / to.width;
    return Matrix4.translationValues(now.left - to.left, now.top - to.top, 0)
      ..multiply(Matrix4.diagonal3Values(scale, scale, 1));
  }
}

/// Draws one cell through the settle's transform; repaints on each settle
/// frame without rebuilding the cell.
class _SettleCell extends SingleChildRenderObjectWidget {
  const _SettleCell({
    required this.settle,
    required this.index,
    required super.child,
  });

  final _Settle settle;
  final int index;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSettleCell(settle, index);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSettleCell renderObject,
  ) {
    renderObject
      ..settle = settle
      ..index = index;
  }
}

class _RenderSettleCell extends RenderTransform {
  _RenderSettleCell(this._settle, this._index)
    : super(transform: _settle.transformFor(_index));

  _Settle _settle;
  int _index;

  set settle(_Settle value) {
    if (identical(value, _settle)) return;
    if (attached) _settle.controller.removeListener(_update);
    _settle = value;
    if (attached) _settle.controller.addListener(_update);
    _update();
  }

  set index(int value) {
    if (value == _index) return;
    _index = value;
    _update();
  }

  void _update() => transform = _settle.transformFor(_index);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _settle.controller.addListener(_update);
    _update();
  }

  @override
  void detach() {
    _settle.controller.removeListener(_update);
    super.detach();
  }
}
