import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import '../models/book_model.dart';
import '../models/cutout_selection.dart';
import '../models/cutout_state.dart';
import '../models/saved_images.dart';
import '../models/segmentation_consent.dart';
import '../repositories/epub_repository.dart';
import '../services/cutout_controller.dart';
import '../services/directory_selector.dart';
import '../services/file_launcher.dart';
import '../services/image_saver.dart';
import '../services/segmentation_engine.dart';
import '../utils/cutout_hit.dart';
import '../utils/hero_rect.dart';
import '../utils/lasso_fill.dart';
import '../utils/viewer_gesture_logic.dart';
import '../widgets/cutout_consent_dialogs.dart';
import '../widgets/cutout_layer.dart';
import '../widgets/cutout_panel.dart';

/// Reports where an [ImageViewerScreen] draws its current picture, for the
/// thumbnail flight. One probe can serve several viewers in turn: it follows
/// the viewer that attached last.
class ViewerPictureProbe {
  _ImageViewerScreenState? _state;

  /// The global rect where the current page draws a picture of size
  /// [picture]: its contain fit in the picture area, through the page's
  /// zoom, pan and drag-down. Null before layout.
  Rect? pictureRect(Size picture) => _state?._pictureRect(picture);

  /// The global rect of the picture area, the box every page is clipped to.
  /// Null before layout.
  Rect? areaRect() => _state?._areaRect();

  /// Lets the viewer take the system Back: true when it put a cutout down and
  /// must stay open.
  bool handleBack() => _state?._handleBack() ?? false;

  void _attach(_ImageViewerScreenState state) => _state = state;

  void _detach(_ImageViewerScreenState state) {
    if (_state == state) _state = null;
  }
}

/// Full-screen viewer: swipe, pinch, drag-down to close, thumbnail strip, and
/// a long press to cut an object out of the picture.
class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({
    super.key,
    required this.images,
    required this.initialIndex,
    required this.directorySelector,
    required this.repository,
    this.onIndexChanged,
    this.onChromeHiddenChanged,
    required this.onClose,
    this.showStrip = true,
    this.probe,
    this.hidePicture = false,
    this.segmentationEngine = const UnsupportedSegmentationEngine(),
    this.bookTitle = '',
    this.imageSaver,
    this.fileLauncher,
  });

  final List<BookImage> images;
  final int initialIndex;
  final DirectorySelector directorySelector;
  final EpubRepository repository;

  /// The book the pictures come from, which names their folder.
  final String bookTitle;

  /// Writes Save and the cutout's Save; null → this platform's, asking
  /// [directorySelector] for a folder where it needs one.
  final ImageSaver? imageSaver;

  /// Opens a saved picture from the message; null → this platform's.
  final FileLauncher? fileLauncher;

  /// Called on every picture change.
  final ValueChanged<int>? onIndexChanged;

  /// Called with true when a tap hides the bars, false when one shows them.
  final ValueChanged<bool>? onChromeHiddenChanged;

  /// Whether the thumbnail strip is shown above the file details.
  final bool showStrip;

  /// Called to close the viewer (Close button, drag-down release).
  final VoidCallback onClose;

  /// Reports where the current picture is drawn while this viewer is mounted.
  final ViewerPictureProbe? probe;

  /// Whether the current page's picture is left undrawn (opacity 0), for a
  /// flight drawing it instead. Other pages and all gestures are unchanged.
  final bool hidePicture;

  /// Finds the object under a long press. Where it is unsupported, a long press
  /// does nothing.
  final SegmentationEngine segmentationEngine;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen>
    with TickerProviderStateMixin {
  static const double _thumb = 56;
  static const double _thumbGap = 2;
  static const double _thumbStep = _thumb + _thumbGap;
  static const _pageDuration = Duration(milliseconds: 300);

  static final ThemeData _theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.dark,
    ),
  );

  late int _index;
  late final PageController _pages;
  late final ScrollController _strip;
  late final AnimationController _spring;
  late final AnimationController _chrome;

  Size _box = Size.zero;

  /// The picture area's element, for its on-screen position.
  BuildContext? _areaContext;

  /// The current page's scale as last built, drag-down shrink included.
  double _pageScale = 1;

  // transform of the current page
  double _scale = 1;
  Offset _offset = Offset.zero;
  double _dragDy = 0;
  double _springFrom = 0;

  // gesture state
  GestureMode _mode = GestureMode.inert;
  Offset _acc = Offset.zero;
  double _startScale = 1;
  Offset _lastFocal = Offset.zero;
  double _handover = 0;
  TouchSession _session = TouchSession.idle;
  bool _stripDragging = false;

  // chrome toggle: a tap is read from the raw pointers (no recognizer, so the
  // scale gesture's start is not delayed)
  bool _hidden = false;
  Offset? _tapDown;
  Duration? _tapDownTime;
  bool _tapSpoiled = false;

  /// The viewer's own messenger: messages of an outer one would lie behind a
  /// full-screen viewer.
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  late final ImageSaver _saver =
      widget.imageSaver ??
      ImageSaver.forPlatform(
        pickDirectory: () => widget.directorySelector.selectDirectory(context),
        repository: widget.repository,
      );
  late final FileLauncher _launcher =
      widget.fileLauncher ?? UrlLauncherFileLauncher();

  // cutout: the long press is timed from the raw pointers too, for the same
  // reason as the tap
  static const double _minCutoutSide = 128;

  /// How far beside the picture a tap still means its edge: about a fingertip.
  static const double _tapSlack = 24;
  late final CutoutController _cutout;
  Timer? _press;

  /// What a tap or a loop on the picture does.
  PointMode _tapMode = PointMode.include;

  /// The places of the current touch, in fractions of the picture, if it may
  /// draw a loop round a part.
  List<Offset>? _strokeWay;

  /// Whether a finger draws it, not a mouse or a pen.
  bool _byFinger = false;

  /// Whether it began where the system takes a Back swipe: such a touch may
  /// end at any moment, so it draws nothing.
  bool _fromEdge = false;

  /// Whether the touch has gone too far to be a tap.
  bool _drawing = false;

  /// The line on screen: [_strokeWay] while [_drawing], but not [_fromEdge].
  final _stroke = ValueNotifier<List<Offset>>(const []);
  bool _savingCutout = false;
  final _barsKey = GlobalKey();

  /// The press waiting for the user's consent; at most one.
  _PendingCutout? _pending;

  /// Whether the engine sends something that the user can read about.
  bool _hasAbout = false;

  /// The height of the bottom bars, which the cutout panel covers.
  double _barsHeight = 0;

  /// The controller's notice already shown.
  CutoutNotice? _notified;

  bool get _instant => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pages = PageController(initialPage: _index);
    _strip = ScrollController(initialScrollOffset: _index * _thumbStep);
    _spring = AnimationController(vsync: this, duration: _pageDuration)
      ..addListener(() {
        setState(() {
          _dragDy =
              _springFrom * (1 - Easing.standard.transform(_spring.value));
        });
      });
    _chrome = AnimationController(vsync: this, duration: Durations.short4);
    widget.probe?._attach(this);
    _cutout = CutoutController(engine: widget.segmentationEngine)
      ..addListener(_onCutout);
    unawaited(_cutout.checkSupport());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final d = _instant ? Duration.zero : Durations.short4;
    _chrome.duration = d;
    _chrome.reverseDuration = d;
  }

  @override
  void dispose() {
    widget.probe?._detach(this);
    _press?.cancel();
    _dropPending();
    _cutout
      ..removeListener(_onCutout)
      ..dispose();
    if (_hidden) _setSystemBars(hidden: false);
    _stroke.dispose();
    _chrome.dispose();
    _spring.dispose();
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ImageViewerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.probe, oldWidget.probe)) {
      oldWidget.probe?._detach(this);
      widget.probe?._attach(this);
    }
    if (widget.initialIndex != oldWidget.initialIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.initialIndex == _index) return;
        _goTo(widget.initialIndex, notify: false);
      });
    }
    if (_index >= widget.images.length ||
        !identical(widget.images[_index].data, oldWidget.images[_index].data)) {
      _cutout.close();
      _dropPending();
    }
  }

  void _close() => widget.onClose();

  // ---- probe --------------------------------------------------------------

  RenderBox? get _areaBox {
    final box = _areaContext?.findRenderObject();
    if (!mounted || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return box;
  }

  Rect? _areaRect() {
    final box = _areaBox;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Rect? _pictureRect(Size picture) {
    final box = _areaBox;
    if (box == null) return null;
    final fit = containFitRect(picture, Offset.zero & _box);
    final s = _pageScale;
    final local = Rect.fromLTWH(
      fit.left * s + _offset.dx,
      fit.top * s + _offset.dy + _dragDy,
      fit.width * s,
      fit.height * s,
    );
    return local.shift(box.localToGlobal(Offset.zero));
  }

  // ---- chrome toggle ------------------------------------------------------

  void _onPointerDown(PointerDownEvent e) {
    _session = _session.pointerDown();
    if (_session.downCount == 1) {
      _tapDown = e.position;
      _tapDownTime = e.timeStamp;
      _tapSpoiled = false;
      if (e.buttons == kPrimaryButton) {
        _press = Timer(kLongPressTimeout, () => _onLongPress(e.position));
      } else if (_cutout.state.isActive) {
        _spoilTap();
      }
      _byFinger = e.kind == PointerDeviceKind.touch;
      _fromEdge = _takesBackSwipe(e.position.dx);
      _strokeWay = _mayDraw(e) ? [?_onCutPicture(e.position, _tapSlack)] : null;
    } else {
      _spoilTap();
      _dropStroke();
    }
  }

  /// The current touch is neither a tap nor a long press.
  void _spoilTap() {
    _tapSpoiled = true;
    _press?.cancel();
  }

  void _onPointerMove(PointerMoveEvent e) {
    final down = _tapDown;
    final moved = down != null && (e.position - down).distance > kTouchSlop;
    if (moved) _spoilTap();
    _draw(e.position, begins: moved);
  }

  void _onPointerUp(PointerUpEvent e) {
    _session = _session.pointerUp();
    if (_session.downCount != 0) return;
    _endStroke();
    final downTime = _tapDownTime;
    if (!_tapSpoiled &&
        downTime != null &&
        e.timeStamp - downTime < kLongPressTimeout) {
      if (_cutout.state.isActive) {
        _addCutoutPoint(e.position);
      } else {
        _toggleChrome();
      }
    }
    _spoilTap();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _session = _session.pointerUp();
    _spoilTap();
    _dropStroke();
  }

  // ---- lasso --------------------------------------------------------------

  /// Whether a touch at [e] may draw: an object is lifted, and it is not
  /// another mouse button.
  bool _mayDraw(PointerDownEvent e) =>
      _cutout.state.current != null && e.buttons == kPrimaryButton;

  bool _takesBackSwipe(double x) {
    final inset = MediaQuery.systemGestureInsetsOf(context);
    return x < inset.left || x > MediaQuery.sizeOf(context).width - inset.right;
  }

  /// Takes the line on to [at], if the touch draws.
  void _draw(Offset at, {required bool begins}) {
    final way = _strokeWay;
    if (way == null || way.isEmpty) return;
    final p = _onCutPicture(at, double.infinity);
    if (p == null) return;
    way.add(p);
    if (begins) _drawing = true;
    if (_drawing && !_fromEdge) _stroke.value = [...way];
  }

  void _endStroke() {
    final loop = _drawing ? _strokeWay : null;
    final shown = _cutPictureRect()?.size;
    _dropStroke();
    if (loop == null || shown == null) return;
    if (!_fromEdge) {
      unawaited(
        _cutout.lasso(_tapMode, loop, shown: shown, byFinger: _byFinger),
      );
    } else if (isLoop([
      for (final p in loop) p.scale(shown.width, shown.height),
    ])) {
      _say(const CutoutNotice.loopAtEdge().message, isError: false);
    }
  }

  /// Forgets the line; the touch draws no more.
  void _dropStroke() {
    _strokeWay = null;
    _drawing = false;
    _stroke.value = const [];
  }

  void _toggleChrome() {
    setState(() => _hidden = !_hidden);
    if (_instant) {
      _chrome.value = _hidden ? 1 : 0;
    } else if (_hidden) {
      _chrome.forward();
    } else {
      _chrome.reverse();
    }
    _setSystemBars(hidden: _hidden);
    widget.onChromeHiddenChanged?.call(_hidden);
  }

  void _setSystemBars({required bool hidden}) {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  // ---- cutout -------------------------------------------------------------

  void _onLongPress(Offset at) {
    if (!_cutout.supported || _cutout.state.isActive || _pending != null) {
      return;
    }
    final image = widget.images[_index];
    final stream = MemoryImage(
      image.data,
    ).resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, synchronous) {
        stream.removeListener(listener);
        // The picture on screen is at hand; one still decoding is not shown
        // yet, so there was nothing to press.
        if (synchronous) _startCutout(info.image.clone(), at);
        info.dispose();
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        _say(
          'Failed to cut out object: the picture cannot be read',
          isError: true,
        );
      },
    );
    stream.addListener(listener);
  }

  void _startCutout(ui.Image picture, Offset at) {
    final size = Size(picture.width.toDouble(), picture.height.toDouble());
    final p = normalisedImagePoint(at, _pictureRect(size));
    if (p == null || size.longestSide <= _minCutoutSide) {
      picture.dispose();
      return;
    }
    // The rest of this touch does nothing more.
    _spoilTap();
    // A pull at the edge may have begun to turn the page.
    _putBack();
    _mode = GestureMode.inert;
    _tapMode = PointMode.include;
    _barsHeight = _barsKey.currentContext?.size?.height ?? 0;
    unawaited(Feedback.forLongPress(context));
    unawaited(_askThenCut(picture, SelectionPoint.include(p.x, p.y)));
  }

  /// Starts the cutout, after the notice if the engine needs consent.
  Future<void> _askThenCut(ui.Image picture, SelectionPoint pressed) async {
    final engine = widget.segmentationEngine;
    final pending = _pending = _PendingCutout(picture);
    final consent = await engine.consent();
    if (!identical(_pending, pending)) return;
    _hasAbout = consent != SegmentationConsent.notNeeded;
    if (consent.mustAsk) {
      // Taken away, the notice answers no; there is nothing left to drop.
      final agreed = await _showNotice(pending);
      if (!agreed) {
        _dropPending();
        return;
      }
      final granted = await engine.grantConsent();
      if (!identical(_pending, pending)) return;
      if (!granted) {
        _dropPending();
        _say('同意沒有存下，所以沒有開始摳圖。請再試一次。', isError: true);
        return;
      }
    }
    _pending = null;
    await _cutout.start(picture, pressed);
  }

  Future<bool> _showNotice(_PendingCutout pending) async {
    // Below the viewer's own theme.
    final context = _messenger.currentContext!;
    final navigator = Navigator.of(context);
    final route = DialogRoute<bool>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) =>
          CutoutConsentDialog(engine: widget.segmentationEngine, say: _say),
    );
    pending.route = route;
    return await navigator.push(route) ?? false;
  }

  /// Forgets the press waiting for consent, and takes its notice away.
  void _dropPending() {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    pending.picture.dispose();
    final route = pending.route;
    if (route == null) return;
    // This may run in the middle of a build, or as the viewer is disposed.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => route.navigator?.removeRoute(route),
    );
  }

  void _openAbout() => unawaited(
    showCutoutAbout(
      _messenger.currentContext!,
      engine: widget.segmentationEngine,
      say: _say,
      onWithdraw: () {
        if (mounted) _cutout.close();
      },
    ),
  );

  /// Where the picture being cut is on screen.
  Rect? _cutPictureRect() {
    final picture = _cutout.picture;
    if (picture == null) return null;
    return _pictureRect(
      Size(picture.width.toDouble(), picture.height.toDouble()),
    );
  }

  /// [at] in fractions of the picture being cut; its edge up to [slack] beside
  /// it.
  Offset? _onCutPicture(Offset at, double slack) {
    final p = normalisedImagePoint(at, _cutPictureRect(), slack: slack);
    return p == null ? null : Offset(p.x, p.y);
  }

  void _addCutoutPoint(Offset at) {
    final p = _onCutPicture(at, _tapSlack);
    if (p == null) return;
    unawaited(_cutout.tap(SelectionPoint.of(_tapMode, p.dx, p.dy)));
  }

  void _onCutout() {
    setState(() {});
    final notice = _cutout.state.notice;
    if (notice != null && !identical(notice, _notified)) {
      _say(notice.message, isError: notice.isError);
    }
    _notified = notice;
  }

  bool _handleBack() {
    if (!_cutout.state.isActive) return false;
    _cutout.close();
    return true;
  }

  // ---- page helpers -------------------------------------------------------

  void _jumpPixels(double pixels) {
    final p = _pages.position;
    _pages.jumpTo(pixels.clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  void _setIndex(int i, {bool notify = true}) {
    if (i == _index) return;
    _cutout.close();
    _dropPending();
    setState(() {
      _index = i;
      _scale = 1;
      _offset = Offset.zero;
    });
    if (notify) widget.onIndexChanged?.call(i);
    if (!_stripDragging && _strip.hasClients) {
      final target = i * _thumbStep;
      if (_instant) {
        _strip.jumpTo(target);
      } else {
        _strip.animateTo(
          target,
          duration: _pageDuration,
          curve: Curves.easeInOut,
        );
      }
    }
  }

  void _animateToPage(int i) {
    if (_instant) {
      _pages.jumpToPage(i);
    } else {
      _pages.animateToPage(i, duration: _pageDuration, curve: Curves.easeInOut);
    }
  }

  void _goTo(int i, {bool notify = true}) {
    if ((i - _index).abs() > 1) {
      _pages.jumpToPage(i);
    } else {
      _animateToPage(i);
    }
    _setIndex(i, notify: notify);
  }

  void _releasePage(double movedPx, double velocityX) {
    final target = ViewerGestureLogic.pageRelease(
      index: _index,
      count: widget.images.length,
      movedPx: movedPx,
      viewportWidth: _box.width,
      velocityX: velocityX,
    );
    _setIndex(target);
    _animateToPage(target);
  }

  void _springBack() {
    if (_instant) {
      setState(() => _dragDy = 0);
    } else {
      _springFrom = _dragDy;
      _spring.forward(from: 0);
    }
  }

  // ---- gestures -----------------------------------------------------------

  void _onStart(ScaleStartDetails d) {
    _spring.stop();
    final inset = MediaQuery.systemGestureInsetsOf(context);
    _mode = ViewerGestureLogic.startMode(
      pointerCount: d.pointerCount,
      startX: d.focalPoint.dx,
      viewportWidth: MediaQuery.sizeOf(context).width,
      insetLeft: inset.left,
      insetRight: inset.right,
      scale: _scale,
      multiTouched: _session.multiTouched,
    );
    // Objects reach the picture's edge, so a cutout takes taps there too; a
    // Back swipe is cancelled by the system or moves too far to be one.
    if (_mode == GestureMode.zoom ||
        _mode == GestureMode.ignore && !_cutout.state.isActive) {
      _spoilTap();
    }
    // A lifted object can be zoomed and panned with two fingers, but not swiped
    // away; one finger draws.
    if (_cutout.state.isActive && _mode == GestureMode.undecided ||
        _cutout.state.current != null &&
            _mode == GestureMode.pan &&
            !_session.multiTouched) {
      _mode = GestureMode.inert;
    }
    _startScale = _scale;
    _lastFocal = d.localFocalPoint;
    _acc = Offset.zero;
    if (_dragDy != 0) setState(() => _dragDy = 0);
  }

  void _onUpdate(ScaleUpdateDetails d) {
    final delta = d.localFocalPoint - _lastFocal;
    _lastFocal = d.localFocalPoint;
    switch (_mode) {
      case GestureMode.zoom:
        final newScale = ViewerGestureLogic.clampScale(_startScale * d.scale);
        final wanted = ViewerGestureLogic.zoomAbout(
          scale: _scale,
          offset: _offset,
          focal: d.localFocalPoint,
          focalDelta: delta,
          newScale: newScale,
        );
        final clamped = ViewerGestureLogic.clampOffset(wanted, newScale, _box);
        setState(() {
          _scale = newScale;
          _offset = clamped.offset;
        });
      case GestureMode.undecided:
        _acc += delta;
        final decided = ViewerGestureLogic.decideAxis(_acc);
        if (decided == GestureMode.undecided) return;
        _mode = decided;
        _spoilTap();
        if (decided == GestureMode.page && _acc.dx.abs() >= _acc.dy.abs()) {
          _jumpPixels(_pages.position.pixels - _acc.dx);
        } else if (decided == GestureMode.dismiss) {
          setState(() => _dragDy = _acc.dy);
        }
      case GestureMode.page:
        _jumpPixels(_pages.position.pixels - delta.dx);
      case GestureMode.dismiss:
        setState(() => _dragDy = math.max(0, _dragDy + delta.dy));
      case GestureMode.pan:
        final r = ViewerGestureLogic.clampOffset(_offset + delta, _scale, _box);
        if (!_cutout.state.isActive) {
          final previous = _handover;
          _handover = ViewerGestureLogic.accumulateEdge(
            previous,
            r.overflowX,
            delta.dx,
          );
          if (previous != 0 || _handover != 0) {
            _jumpPixels(_index * _box.width - _handover);
          }
        }
        setState(() => _offset = r.offset);
      case GestureMode.inert:
      case GestureMode.ignore:
        break;
    }
  }

  /// Puts back, at once and without animation, whatever the gesture displaced.
  void _putBack() {
    switch (_mode) {
      case GestureMode.page:
        _pages.jumpToPage(_index);
      case GestureMode.dismiss:
        _spring.stop();
        setState(() => _dragDy = 0);
      case GestureMode.pan:
        if (_handover != 0) {
          _handover = 0;
          _pages.jumpToPage(_index);
        }
      case GestureMode.undecided:
      case GestureMode.zoom:
      case GestureMode.inert:
      case GestureMode.ignore:
        break;
    }
  }

  void _onEnd(ScaleEndDetails d) {
    if (!ViewerGestureLogic.isFinalEnd(d.pointerCount)) {
      _putBack();
      _mode = GestureMode.inert;
      return;
    }
    final v = d.velocity.pixelsPerSecond;
    switch (_mode) {
      case GestureMode.page:
        _releasePage(_index * _box.width - _pages.position.pixels, v.dx);
      case GestureMode.pan:
        if (_handover != 0) {
          final moved = _handover;
          _handover = 0;
          _releasePage(moved, v.dx);
        }
      case GestureMode.dismiss:
        if (ViewerGestureLogic.dismissRelease(_dragDy, v.dy)) {
          _close();
        } else {
          _springBack();
        }
      case GestureMode.undecided:
      case GestureMode.zoom:
      case GestureMode.inert:
      case GestureMode.ignore:
        break;
    }
    _mode = GestureMode.inert;
  }

  // ---- strip --------------------------------------------------------------

  bool _onStripScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _stripDragging = true;
    }
    if (n is ScrollUpdateNotification && _stripDragging) {
      final i = (n.metrics.pixels / _thumbStep).round().clamp(
        0,
        widget.images.length - 1,
      );
      if (i != _index) {
        _pages.jumpToPage(i);
        _setIndex(i);
      }
    }
    if (n is ScrollEndNotification && _stripDragging) {
      _stripDragging = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_strip.hasClients) return;
        final target = _index * _thumbStep;
        if (_instant) {
          _strip.jumpTo(target);
        } else {
          _strip.animateTo(
            target,
            duration: const Duration(milliseconds: 200),
            curve: Easing.standard,
          );
        }
      });
    }
    return false;
  }

  // ---- build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _theme,
      child: AnimatedBuilder(
        animation: _chrome,
        builder: (context, _) => Builder(builder: _buildThemed),
      ),
    );
  }

  Widget _buildThemed(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final f = (_dragDy / size.height).clamp(0.0, 1.0);
    _pageScale = _scale * (1 - f * 0.3);
    final bars = 1 - (f * 4).clamp(0.0, 1.0);
    final image = widget.images[_index];

    final t = Easing.standard.transform(_chrome.value);
    final barsOpacity = bars * (1 - t);
    final cutting = _cutout.state.isActive;

    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Material(
          key: const Key('viewer-background'),
          color: Colors.black.withValues(alpha: 1 - f),
          child: _underPanel(
            cutting,
            Column(
              children: [
                ClipRect(
                  key: const Key('viewer-top-bar'),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: 1 - t,
                    child: IgnorePointer(
                      ignoring: _hidden,
                      child: Opacity(
                        opacity: barsOpacity,
                        child: SafeArea(
                          bottom: false,
                          child: SizedBox(
                            height: 56,
                            child: Center(
                              child: Text(
                                'Image ${_index + 1} of ${widget.images.length}',
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(child: _buildPictureArea(f)),
                ExcludeSemantics(
                  excluding: cutting,
                  child: ExcludeFocus(
                    excluding: cutting,
                    child: ClipRect(
                      key: const Key('viewer-bottom-bar'),
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1 - t,
                        child: IgnorePointer(
                          ignoring: _hidden,
                          child: Opacity(
                            opacity: barsOpacity,
                            child: Container(
                              key: _barsKey,
                              color: cs.surfaceContainer,
                              child: SafeArea(
                                top: false,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.showStrip)
                                      _buildStrip(cs, size.width),
                                    _buildMeta(cs, image),
                                    _buildBar(cs, image),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [child] with the cutout panel over its bottom while [cutting].
  Widget _underPanel(bool cutting, Widget child) {
    final state = _cutout.state;
    return Stack(
      children: [
        Positioned.fill(child: child),
        if (cutting)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: CutoutPanel(
              analysing: state.status == CutoutStatus.analysing,
              mode: _tapMode,
              area: _cutout.area,
              minHeight: _barsHeight,
              onMode: (m) => setState(() => _tapMode = m),
              onArea: _cutout.dragArea,
              onAreaEnd: _cutout.endArea,
              onAbout: _hasAbout ? _openAbout : null,
              onUndo: state.canUndo ? _cutout.undo : null,
              onRedo: state.canRedo ? _cutout.redo : null,
              onInvert: state.canInvert ? _cutout.invert : null,
              onClose: _cutout.close,
              onSave: state.busy || _savingCutout ? null : _saveCutout,
            ),
          ),
      ],
    );
  }

  Widget _buildPictureArea(double f) {
    return LayoutBuilder(
      key: const Key('viewer-picture-area'),
      builder: (context, constraints) {
        if (_strokeWay != null && _box != constraints.biggest) {
          // The picture moves from under the finger.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _dropStroke();
          });
        }
        _box = constraints.biggest;
        _areaContext = context;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _onStart,
            onScaleUpdate: _onUpdate,
            onScaleEnd: _onEnd,
            child: PageView.builder(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.images.length,
              itemBuilder: (context, i) {
                Widget child = Image.memory(
                  widget.images[i].data,
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stackTrace) => const Center(
                    child: Icon(
                      Icons.broken_image,
                      size: 64,
                      color: Colors.red,
                    ),
                  ),
                );
                if (i == _index) {
                  if (widget.hidePicture) {
                    child = Opacity(opacity: 0, child: child);
                  }
                  final s = _scale * (1 - f * 0.3);
                  final lifting = _cutout.picture;
                  final selection = _cutout.state.current?.selection;
                  if (lifting != null && !widget.hidePicture) {
                    child = Stack(
                      fit: StackFit.expand,
                      children: [
                        child,
                        CutoutLayer(
                          picture: lifting,
                          scale: s,
                          pressed: _cutout.state.pressed,
                          object: _cutout.object,
                          markers: selection?.markers ?? const [],
                          inverted: selection?.inverted ?? false,
                          stroke: _stroke,
                        ),
                      ],
                    );
                  }
                  child = Transform(
                    key: const Key('viewer-current-transform'),
                    transform: Matrix4.identity()
                      ..translateByDouble(
                        _offset.dx,
                        _offset.dy + _dragDy,
                        0,
                        1,
                      )
                      ..scaleByDouble(s, s, 1, 1),
                    child: child,
                  );
                }
                return ClipRect(child: child);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildStrip(ColorScheme cs, double width) {
    return SizedBox(
      height: _thumb + 16,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onStripScroll,
        child: ListView.separated(
          controller: _strip,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(
            vertical: 8,
            horizontal: (width - _thumb) / 2,
          ),
          itemCount: widget.images.length,
          separatorBuilder: (context, i) => const SizedBox(width: _thumbGap),
          itemBuilder: (context, i) => GestureDetector(
            key: Key('viewer-thumb-$i'),
            onTap: () => _goTo(i),
            child: Opacity(
              opacity: i == _index ? 1 : 0.6,
              child: Container(
                width: _thumb,
                height: _thumb,
                foregroundDecoration: i == _index
                    ? BoxDecoration(
                        border: Border.all(color: cs.primary, width: 3),
                      )
                    : null,
                child: Image.memory(
                  widget.images[i].data,
                  fit: BoxFit.cover,
                  cacheWidth: 168,
                  errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.broken_image, color: Colors.red),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMeta(ColorScheme cs, BookImage image) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            image.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cs.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '${image.mimeType} · ${_formatFileSize(image.data.length)}',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildBar(ColorScheme cs, BookImage image) {
    return SizedBox(
      height: 80,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 8),
        child: Row(
          children: [
            IconButton(
              color: cs.onSurface,
              icon: const Icon(Icons.close),
              tooltip: 'Close',
              onPressed: _close,
            ),
            IconButton(
              color: cs.onSurface,
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Previous image',
              onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
            ),
            IconButton(
              color: cs.onSurface,
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next image',
              onPressed: _index < widget.images.length - 1
                  ? () => _goTo(_index + 1)
                  : null,
            ),
            const Spacer(),
            FilledButton.icon(
              icon: const Icon(Icons.save_alt, size: 18),
              label: const Text('Save'),
              onPressed: () => _saveImage(
                name: image.name,
                mimeType: image.mimeType,
                data: Future.value(image.data),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _showError(String message) => _say(message, isError: true);

  void _say(String message, {required bool isError}) {
    if (!mounted) return;
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Saves the lifted object as `<picture>-cutout.png`, beside any earlier one.
  Future<void> _saveCutout() async {
    // Starts from what is lifted now, while the directory is being picked.
    final png = _cutout.encodePng()..ignore();
    final image = widget.images[_index];
    final base = path.basenameWithoutExtension(image.name);
    setState(() => _savingCutout = true);
    await _saveImage(
      name: '$base-cutout.png',
      mimeType: 'image/png',
      data: png,
      keepBoth: true,
    );
    if (mounted) setState(() => _savingCutout = false);
  }

  /// Saves a picture and names it in a message that can open it.
  Future<void> _saveImage({
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  }) async {
    final SavedImages? saved;
    try {
      saved = await _saver.saveOne(
        book: widget.bookTitle,
        name: name,
        mimeType: mimeType,
        data: data,
        keepBoth: keepBoth,
      );
    } on DirectoryPickFailed catch (e) {
      final error = e.error;
      _showError(
        error is PlatformException
            ? 'Unable to open directory picker: ${error.message ?? error.code}'
            : 'Unexpected error selecting directory: $error',
      );
      return;
    } on SavePermissionDenied {
      _showError('Failed to save image: permission denied');
      return;
    } on FileSystemException catch (e) {
      _showError('Failed to save image: ${e.osError?.message ?? e.message}');
      return;
    } catch (e) {
      _showError('Failed to save image: $e');
      return;
    }
    if (saved is! SavedOne || !mounted) return;
    final SavedOne one = saved;
    final canOpen = _launcher.canOpenSaved(one) && canOpenName(one.name);
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(one.name),
        duration: const Duration(seconds: 3),
        // With an action it would otherwise stay, over the bars' buttons.
        persist: false,
        action: canOpen
            ? SnackBarAction(label: 'Open', onPressed: () => _open(one))
            : null,
      ),
    );
  }

  Future<void> _open(SavedImages saved) async {
    if (!await _launcher.open(saved)) {
      _showError('Failed to open image: no app could open it');
    }
  }
}

/// A long press that waits for the user's consent.
class _PendingCutout {
  _PendingCutout(this.picture);

  final ui.Image picture;

  /// The notice, once it is shown.
  Route<bool>? route;
}
