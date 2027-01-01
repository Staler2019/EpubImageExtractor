import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/book_model.dart';
import '../repositories/epub_repository.dart';
import '../screens/image_viewer_screen.dart';
import '../services/directory_selector.dart';
import '../services/segmentation_engine.dart';
import '../utils/gallery_zoom.dart';
import '../utils/responsive.dart';
import '../utils/split_view_geometry.dart';
import 'hero_flight.dart';
import 'image_grid.dart';

/// Tablet / desktop content: sidebar and gallery side by side. Tapping a
/// gallery cell slides the sidebar out, collapses the title row, narrows the
/// gallery and slides a picture pane in from the right.
///
/// The shown picture lives in the parent ([shownIndex], [onShow], [onClose]).
/// While [splitEnabled] is off a tap only reports the cell; the parent shows
/// the picture its own way.
///
/// The tapped thumbnail flies from its cell into the pane on open, and back
/// into the current picture's cell on close, while its cell is on screen.
class TabletSplitView extends StatefulWidget {
  /// Creates the split view.
  const TabletSplitView({
    super.key,
    required this.title,
    required this.sidebar,
    required this.sidebarWidth,
    required this.images,
    required this.emptyState,
    required this.closedColumns,
    this.openColumns = 3,
    this.closedColumnLevels = const [],
    this.onLevelChanged,
    required this.cacheImageWidth,
    required this.onShow,
    required this.onClose,
    this.shownIndex,
    this.splitEnabled = true,
    this.repository = const EpubRepository(),
    this.directorySelector = const FilePickerDirectorySelector(),
    this.gridProbe,
    this.segmentationEngine = const UnsupportedSegmentationEngine(),
    this.bookTitle = '',
  });

  /// Title shown in the title row while the split view is closed.
  final String title;

  /// The book the pictures come from, which names their saved folder.
  final String bookTitle;

  /// Sidebar content, laid out at [sidebarWidth].
  final Widget sidebar;

  /// Width of the sidebar (without its divider).
  final double sidebarWidth;

  /// Extracted images, or null when there is nothing to show.
  final List<BookImage>? images;

  /// Shown in the gallery slot when [images] is null.
  final Widget emptyState;

  /// Gallery columns while the split view is closed.
  final int closedColumns;

  /// Gallery columns while the split view is open: the narrow left gallery
  /// shows the phone count of the current zoom level.
  final int openColumns;

  /// The column count of each zoom level while closed. When not empty the
  /// gallery can be pinched: closed with these levels, open with the phone
  /// set ([phoneColumnLevels]). When empty the pinch is off.
  final List<int> closedColumnLevels;

  /// Called with the new level when a pinch on the gallery snaps to another
  /// level.
  final ValueChanged<int>? onLevelChanged;

  /// Cache width hint for gallery thumbnails (pixels).
  final int cacheImageWidth;

  /// Index of the shown picture, or null when nothing is shown.
  final int? shownIndex;

  /// Whether a shown picture opens the split view here.
  final bool splitEnabled;

  /// Called with the index of a tapped cell or of a pane picture change.
  final ValueChanged<int> onShow;

  /// Called once when the split view starts to close.
  final VoidCallback onClose;

  /// Repository used for single-image save operations.
  final EpubRepository repository;

  /// Selector to choose the directory when saving a single image.
  final DirectorySelector directorySelector;

  /// Reports the gallery's cells; shared with the parent's full-screen layer,
  /// which shows the picture while [splitEnabled] is off. When null the
  /// split view keeps its own.
  final ImageGridProbe? gridProbe;

  /// Finds the object under a long press in the viewer.
  final SegmentationEngine segmentationEngine;

  @override
  State<TabletSplitView> createState() => _TabletSplitViewState();
}

class _TabletSplitViewState extends State<TabletSplitView>
    with TickerProviderStateMixin {
  static const _openDuration = Duration(milliseconds: 400);
  static const _closeDuration = Duration(milliseconds: 200);
  static const _collapseDuration = Durations.medium2;

  late final AnimationController _controller;
  late final Animation<double> _progress;
  late final AnimationController _collapse;
  late final Animation<double> _collapseProgress;

  /// Index shown in the pane; null while the split view is closed.
  int? _open;

  /// Index pushed into the pane (kept in step with [_open]).
  int? _requested;

  int _scrollRequest = 0;

  /// The pane's bars are hidden by a tap on its picture; the handle follows.
  bool _chromeHidden = false;

  ImageGridProbe? _ownGridProbe;

  ImageGridProbe get _gridProbe =>
      widget.gridProbe ?? (_ownGridProbe ??= ImageGridProbe());

  /// Reports where the pane draws its current picture, for the flight.
  final _pictureProbe = ViewerPictureProbe();

  /// The picture flying in the running open or close, if any.
  int? _flyIndex;
  bool _flying = false;

  bool _canFly(int index) =>
      _gridProbe.cellRect(index) != null &&
      !MediaQuery.disableAnimationsOf(context);

  void _land() {
    _flyIndex = null;
    _flying = false;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_onStatus);
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Easing.emphasizedDecelerate,
      reverseCurve: Easing.emphasizedAccelerate,
    );
    _collapse = AnimationController(vsync: this);
    _collapseProgress = CurvedAnimation(
      parent: _collapse,
      curve: Easing.standard,
    );
    final shown = widget.shownIndex;
    if (widget.splitEnabled && shown != null) {
      _open = _requested = shown;
      _controller.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final instant = MediaQuery.disableAnimationsOf(context);
    _controller.duration = instant ? Duration.zero : _openDuration;
    _controller.reverseDuration = instant ? Duration.zero : _closeDuration;
    final collapse = instant ? Duration.zero : _collapseDuration;
    _collapse.duration = collapse;
    _collapse.reverseDuration = collapse;
  }

  @override
  void didUpdateWidget(TabletSplitView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shown = widget.shownIndex;
    if (!identical(widget.images, oldWidget.images) && _open != null) {
      _reset();
    } else if (oldWidget.splitEnabled && !widget.splitEnabled) {
      if (_open != null) _reset();
    } else if (!oldWidget.splitEnabled && widget.splitEnabled) {
      if (shown != null) {
        _open = _requested = shown;
        _controller.value = 1;
      }
    } else if (shown == null) {
      if (oldWidget.shownIndex != null && _open != null && !_reversing) {
        _reset();
      }
    } else if (shown != oldWidget.shownIndex &&
        _open != null &&
        shown != _open) {
      _open = _requested = shown;
    }
  }

  bool get _reversing => _controller.status == AnimationStatus.reverse;

  /// Closes at once, without the animation.
  void _reset() {
    _land();
    _open = _requested = null;
    _chromeHidden = false;
    _controller.value = 0;
    _collapse.value = 0;
  }

  @override
  void dispose() {
    _controller.dispose();
    _collapse.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      // The first post-frame scroll ran at the still-wide width.
      setState(() {
        _scrollRequest++;
        _land();
      });
    } else if (status == AnimationStatus.dismissed) {
      _land();
      if (_open == null) return;
      setState(() {
        _open = _requested = null;
        _chromeHidden = false;
      });
      _collapse.value = 0;
    }
  }

  bool get _collapsed =>
      _collapse.status == AnimationStatus.forward ||
      _collapse.status == AnimationStatus.completed;

  void _toggleCollapse() {
    if (_collapsed) {
      _collapse.reverse();
    } else {
      _collapse.forward();
    }
  }

  void _openAt(int index) {
    if (_reversing) return;
    if (widget.splitEnabled) {
      final wasClosed = _open == null;
      setState(() => _open = _requested = index);
      if (wasClosed) {
        _flyIndex = index;
        _flying = _canFly(index);
        _controller.forward(from: 0);
      }
    }
    widget.onShow(index);
  }

  void _close() {
    final open = _open;
    if (open == null || _reversing) return;
    _flyIndex = open;
    _flying = _canFly(open);
    widget.onClose();
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _open == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_pictureProbe.handleBack()) _close();
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_progress, _collapseProgress]),
        builder: (context, _) => _buildBody(context, _progress.value),
      ),
    );
  }

  Widget _buildBody(BuildContext context, double o) {
    return Column(
      children: [
        ClipRect(
          key: const Key('split-title-collapse'),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1 - o,
            child: AppBar(title: Text(widget.title)),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final geometry = SplitViewGeometry.compute(
                totalWidth: constraints.maxWidth,
                sidebarWidth: widget.sidebarWidth,
                openProgress: o,
                collapseProgress: _collapseProgress.value,
              );
              return _buildStack(context, geometry, o);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStack(
    BuildContext context,
    SplitViewGeometry geometry,
    double o,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final divider = VerticalDivider(
      width: SplitViewGeometry.divider,
      thickness: 1,
      color: colorScheme.outlineVariant,
    );
    final images = widget.images;
    final open = _open;
    final flyIndex = _flyIndex;
    final flying = _flying && _controller.isAnimating && flyIndex != null;
    final gridProbe = _gridProbe;

    return Stack(
      children: [
        Positioned(
          key: const Key('split-sidebar'),
          left: 0,
          top: 0,
          bottom: 0,
          width: geometry.sidebarWidth,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerRight,
              minWidth: widget.sidebarWidth + SplitViewGeometry.divider,
              maxWidth: widget.sidebarWidth + SplitViewGeometry.divider,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: widget.sidebarWidth, child: widget.sidebar),
                  divider,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          key: const Key('split-gallery'),
          left: geometry.galleryLeft,
          top: 0,
          bottom: 0,
          width: geometry.galleryWidth,
          child: images == null
              ? widget.emptyState
              : _buildGallery(context, images, o),
        ),
        if (open != null)
          Positioned(
            key: const Key('split-divider'),
            left: geometry.paneLeft - SplitViewGeometry.divider,
            top: 0,
            bottom: 0,
            width: SplitViewGeometry.divider,
            child: divider,
          ),
        if (open != null && images != null)
          Positioned(
            key: const Key('split-pane'),
            left: geometry.paneLeft,
            top: 0,
            bottom: 0,
            width: geometry.paneWidth,
            child: ImageViewerScreen(
              images: images,
              initialIndex: _requested ?? open,
              showStrip: false,
              probe: _pictureProbe,
              hidePicture: flying,
              segmentationEngine: widget.segmentationEngine,
              onClose: _close,
              onChromeHiddenChanged: (h) => setState(() => _chromeHidden = h),
              onIndexChanged: (i) {
                setState(() => _open = _requested = i);
                widget.onShow(i);
              },
              directorySelector: widget.directorySelector,
              repository: widget.repository,
              bookTitle: widget.bookTitle,
            ),
          ),
        if (open != null && images != null)
          Positioned(
            key: const Key('split-collapse-handle'),
            left: geometry.handleLeft,
            top: 0,
            bottom: 0,
            width: SplitViewGeometry.handleSize,
            child: IgnorePointer(
              ignoring: _chromeHidden,
              child: AnimatedOpacity(
                opacity: _chromeHidden ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Durations.short4,
                curve: Easing.standard,
                child: Center(
                  child: IconButton.filledTonal(
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(
                        SplitViewGeometry.handleSize,
                      ),
                    ),
                    tooltip: _collapsed ? 'Expand gallery' : 'Collapse gallery',
                    onPressed: _toggleCollapse,
                    icon: Transform.rotate(
                      angle: math.pi * _collapseProgress.value,
                      child: const Icon(Icons.chevron_left),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (flying && images != null)
          Positioned.fill(
            child: IgnorePointer(
              child: HeroFlight(
                image: gridProbe.thumbnail(flyIndex),
                progress: _progress,
                cell: () => gridProbe.cellRect(flyIndex),
                shown: _pictureProbe.pictureRect,
                area: _pictureProbe.areaRect,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildGallery(BuildContext context, List<BookImage> images, double o) {
    final padding = Responsive.contentPadding(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top * o),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRect(
            key: const Key('split-header-collapse'),
            child: Align(
              alignment: Alignment.bottomLeft,
              heightFactor: 1 - o,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  padding.left,
                  padding.top,
                  padding.right,
                  8,
                ),
                child: Text(
                  '${images.length} image${images.length == 1 ? '' : 's'} '
                  'found',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ImageGrid(
              images: images,
              crossAxisCount: _open == null
                  ? widget.closedColumns
                  : widget.openColumns,
              columnLevels: _open == null
                  ? widget.closedColumnLevels
                  : (widget.closedColumnLevels.isEmpty
                        ? const []
                        : phoneColumnLevels),
              onLevelChanged: widget.onLevelChanged,
              cacheImageWidth: widget.cacheImageWidth,
              directorySelector: widget.directorySelector,
              repository: widget.repository,
              selectedIndex: widget.splitEnabled ? _open : widget.shownIndex,
              showRing: widget.splitEnabled,
              onOpen: _openAt,
              scrollRequest: _scrollRequest,
              probe: _gridProbe,
            ),
          ),
        ],
      ),
    );
  }
}
