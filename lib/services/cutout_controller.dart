import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';
import '../models/cutout_state.dart';
import '../models/lasso_region.dart';
import '../utils/cutout_mask.dart';
import '../utils/lasso_fill.dart';
import 'cutout_renderer.dart';
import 'segmentation_engine.dart';

/// Runs the cutout of one viewer: the long press that lifts an object, the
/// points, the loops and the area that refine it, keeping the rest instead,
/// undo and redo, and the finished PNG.
class CutoutController extends ChangeNotifier {
  CutoutController({
    required SegmentationEngine engine,
    CutoutRenderer renderer = const CutoutRenderer(),
  }) : _engine = engine,
       _renderer = renderer;

  final SegmentationEngine _engine;
  final CutoutRenderer _renderer;

  CutoutState _state = const CutoutState.idle();
  CutoutState get state => _state;

  bool _supported = false;

  /// Whether a long press can cut; false until the engine has answered.
  bool get supported => _supported;

  ui.Image? _picture;

  /// The picture being cut, while active.
  ui.Image? get picture => _picture;

  /// [picture]'s pixels as the engine got them; loops snap to their edges.
  CutoutPixels? _pixels;

  CutoutObject? _object;

  /// The lifted object.
  CutoutObject? get object => _object;

  /// The selection under the finger while the Area slider is dragged.
  CutoutSelection? _dragged;

  /// The Area slider's value.
  double get area =>
      (_dragged ?? _state.current?.selection)?.area ??
      100 * (1 - _engine.traits.firstCut);

  /// Goes up when the work in progress no longer counts.
  int _run = 0;
  bool _disposed = false;

  Future<void> checkSupport() async {
    _supported = await _engine.isSupported();
  }

  /// Looks for the object at [pressed] in [picture], which this controller
  /// then owns.
  Future<void> start(ui.Image picture, SelectionPoint pressed) async {
    if (!_supported || _disposed || _state.isActive) {
      picture.dispose();
      return;
    }
    if (CutoutRenderer.isTooLarge(picture.width, picture.height)) {
      picture.dispose();
      _set(CutoutState.failure(_failed('the picture is too large')));
      return;
    }
    final run = ++_run;
    _picture = picture;
    _set(CutoutState.analysing(pressed));
    CutoutNotice notice;
    try {
      final selection = CutoutSelection.first(
        pressed,
        cut: _engine.traits.firstCut,
      );
      final pixels = await _renderer.readPixels(picture);
      if (run != _run) return;
      _pixels = pixels;
      await _engine.load(pixels.rgba, pixels.width, pixels.height);
      if (run != _run) return;
      final (:mask, :object) = await _find(selection);
      if (run != _run) {
        object?.dispose();
        return;
      }
      if (mask != null && object != null) {
        _object = object;
        _set(CutoutState.lifted(CutoutStep(selection: selection, mask: mask)));
        return;
      }
      notice = const CutoutNotice.notFound();
    } catch (e) {
      if (run != _run) return;
      if (_isWithdrawn(e)) return close();
      notice = _failed(_reason(e));
    }
    _letGo();
    _set(CutoutState.failure(notice));
  }

  /// How far a line may be off, in pixels on screen: a finger covers what it
  /// goes round.
  static const double _fingerOff = 15;

  /// The same for a mouse or a pen.
  static const double _drawnOff = 5;

  /// The same in pixels of the picture: finer is noise, and coarser finds other
  /// edges.
  static const double _minBand = 3;
  static const double _maxBand = 16;

  /// Points tapped and loops drawn but not added yet, the next one first.
  final _waiting = <Future<void> Function()>[];

  /// Adds [point] to the lifted object's selection, after the step that is
  /// being computed and the drag of the Area slider, if any.
  Future<void> tap(SelectionPoint point) async {
    if (_state.current == null) return;
    _waiting.add(() => _add(point));
    await _addWaiting();
  }

  /// Adds the inside of [loop] to what is kept, or takes it away, in turn with
  /// the taps. The loop is in fractions of the picture, which is [shown] pixels
  /// large on screen. One drawn [byFinger] stands for the thing it goes round;
  /// any other is moved onto the edges near it.
  Future<void> lasso(
    PointMode mode,
    List<ui.Offset> loop, {
    required ui.Size shown,
    required bool byFinger,
  }) async {
    if (_state.current == null) return;
    final drawn = [
      for (final p in loop) ui.Offset(p.dx * shown.width, p.dy * shown.height),
    ];
    if (!isLoop(drawn)) {
      _set(
        _state.copyWith(
          busy: _state.busy,
          pressed: _state.pressed,
          notice: const CutoutNotice.emptyLoop(),
        ),
      );
      return;
    }
    final region = LassoRegion.of(mode, loop);
    _waiting.add(() => _addRegion(region, shown.width, byFinger: byFinger));
    await _addWaiting();
  }

  /// Adds the waiting points and loops, unless a step is being computed or the
  /// slider is dragged: those do it when done.
  Future<void> _addWaiting() async {
    while (_waiting.isNotEmpty && !_state.busy && _dragged == null) {
      await _waiting.removeAt(0)();
    }
  }

  Future<void> _add(SelectionPoint point) => _refine(point, (current) async {
    final based = current.selection.toBase(point);
    final selection = current.selection.addPoint(
      based,
      cutAfterInclude: _engine.traits.addTapCut,
    );
    final (:mask, :object) = await _find(selection, probe: point);
    if (_isTaken(point, based, selection, mask, object)) {
      return (
        step: mask == null
            ? null
            : CutoutStep(selection: selection, mask: mask),
        object: object,
        notice: const CutoutNotice.notFound(),
      );
    }
    // The marker would claim what the object does not show.
    object?.dispose();
    final area = current.selection.area;
    return (
      step: null,
      object: null,
      notice: CutoutNotice.notTaken(
        point.mode,
        areaLeft: point.mode == PointMode.include
            ? area < CutoutSelection.maxArea
            : area > CutoutSelection.minArea,
      ),
    );
  });

  Future<void> _addRegion(
    LassoRegion drawn,
    double shownWidth, {
    required bool byFinger,
  }) => _refine(drawn.marker, (current) async {
    final pixels = _pixels!;
    final loop = drawn.lines.single;
    final scale = pixels.width / shownWidth;
    final lines = byFinger
        ? await _renderer.refine(pixels, loop, reach: _fingerOff * scale)
        : [
            await _renderer.snap(
              pixels,
              loop,
              band: (_drawnOff * scale).clamp(_minBand, _maxBand),
            ),
          ];
    final mode = current.selection.baseMode(drawn.mode);
    final step = CutoutStep(
      selection: current.selection.addRegion(LassoRegion.outlined(mode, lines)),
      mask: current.mask,
    );
    return (
      step: step,
      object: await _cut(step.mask, step.selection),
      notice: const CutoutNotice.notFound(),
    );
  });

  /// Runs [work] on the current step, with a spinner at [at]. Its step is added
  /// if it comes with an object; otherwise its notice is shown.
  Future<void> _refine(
    SelectionPoint at,
    Future<({CutoutStep? step, CutoutObject? object, CutoutNotice notice})>
    Function(CutoutStep current)
    work,
  ) async {
    final run = ++_run;
    CutoutNotice notice;
    _set(_state.copyWith(busy: true, pressed: at));
    try {
      final done = await work(_state.current!);
      final (:step, :object, notice: refused) = done;
      if (run != _run) {
        object?.dispose();
        return;
      }
      if (step != null && object != null) {
        _replaceObject(object, _state.push(step));
        return;
      }
      notice = refused;
    } catch (e) {
      if (run != _run) return;
      if (_isWithdrawn(e)) return close();
      notice = _isFull(e)
          ? const CutoutNotice.tooManyPoints()
          : _failed(_reason(e));
    }
    _set(_state.copyWith(busy: false, notice: notice));
  }

  /// Whether [point], added to the engine's points as [based], did what the
  /// user meant. Not checked for one that takes away from the object itself.
  bool _isTaken(
    SelectionPoint point,
    SelectionPoint based,
    CutoutSelection selection,
    ConfidenceMask? mask,
    CutoutObject? object,
  ) {
    if (based.mode == PointMode.include) {
      return selection.isInRegion(based) ||
          mask != null &&
              takesIn(
                mask,
                based,
                cut: selection.cut,
                halfWidth: _engine.traits.halfWidth,
              );
    }
    // A sure spot apart from the object is kept too, so the mask cannot tell.
    final kept = point.mode == PointMode.include ? object?.probed : null;
    return kept == null || kept >= 128;
  }

  bool _cutting = false;

  /// Areas still to be cut: the ends of drags, and at most one value of a drag
  /// going on.
  final _wanted = <({CutoutSelection selection, bool last})>[];

  /// Recuts at [area] while the slider moves; no step is added yet.
  Future<void> dragArea(double area) => _setArea(area, last: false);

  /// Ends a slider drag at [area]: one step, whatever happened in between.
  Future<void> endArea(double area) => _setArea(area, last: true);

  Future<void> _setArea(double area, {required bool last}) async {
    final current = _state.current;
    if (current == null || _state.busy) return;
    final selection = current.selection.withArea(area);
    _dragged = selection;
    if (_wanted.isNotEmpty && !_wanted.last.last) _wanted.removeLast();
    _wanted.add((selection: selection, last: last));
    notifyListeners();
    if (_cutting) return;
    // One cut at a time; a value replaced while waiting is never cut.
    _cutting = true;
    final run = ++_run;
    try {
      while (_wanted.isNotEmpty) {
        final wanted = _wanted.removeAt(0);
        CutoutObject? object;
        CutoutNotice? notice;
        try {
          object = await _cut(current.mask, wanted.selection);
        } catch (e) {
          notice = _failed(_reason(e));
        }
        if (run != _run) {
          object?.dispose();
          return;
        }
        if (object != null) {
          _kept = wanted.selection;
          _replaceObject(object, _state);
        }
        // A failure on the way is not told: the drag may still end well.
        if (!wanted.last) continue;
        _endDrag(current);
        if (notice != null) _set(_state.copyWith(busy: false, notice: notice));
      }
    } finally {
      if (run == _run) _cutting = false;
    }
    await _addWaiting();
  }

  /// The selection of the last cut that kept something in this drag.
  CutoutSelection? _kept;

  void _endDrag(CutoutStep from) {
    final kept = _kept;
    _kept = null;
    // The next drag may have begun already.
    if (_wanted.isEmpty) _dragged = null;
    _set(
      kept == null
          ? _state
          : _state.push(CutoutStep(selection: kept, mask: from.mask)),
    );
  }

  /// Takes back the last step.
  Future<void> undo() async {
    if (_state.canUndo) await _moveTo(_state.undo());
  }

  /// Brings back the step taken back last.
  Future<void> redo() async {
    if (_state.canRedo) await _moveTo(_state.redo());
  }

  /// Keeps what is left out now, and leaves out the rest: one step.
  Future<void> invert() async {
    final current = _state.current;
    if (current == null || !_state.canInvert) return;
    await _moveTo(
      _state.push(
        CutoutStep(selection: current.selection.invert(), mask: current.mask),
      ),
    );
  }

  /// Shows the current step of [target], unless it keeps nothing.
  Future<void> _moveTo(CutoutState target) async {
    if (_dragged != null) return;
    final run = ++_run;
    final step = target.current!;
    _set(_state.copyWith(busy: true));
    try {
      final object = await _cut(step.mask, step.selection);
      if (run != _run) {
        object?.dispose();
        return;
      }
      if (object != null) {
        _replaceObject(object, target);
      } else {
        const notice = CutoutNotice.notFound();
        _set(_state.copyWith(busy: false, notice: notice));
      }
    } catch (e) {
      if (run != _run) return;
      _set(_state.copyWith(busy: false, notice: _failed(_reason(e))));
    }
    await _addWaiting();
  }

  /// Puts the object down and forgets the selection.
  void close() {
    if (!_state.isActive) return;
    _letGo();
    _set(const CutoutState.idle());
  }

  /// The lifted object as a transparent PNG.
  Future<Uint8List> encodePng() => _renderer.encodePng(_picture!, _object!);

  @override
  void dispose() {
    _disposed = true;
    if (_state.isActive) _letGo();
    super.dispose();
  }

  /// The engine's mask for [selection], and what it keeps; each null when there
  /// is none.
  Future<({ConfidenceMask? mask, CutoutObject? object})> _find(
    CutoutSelection selection, {
    SelectionPoint? probe,
  }) async {
    final mask = await _engine.segment(selection.points);
    if (mask == null) return (mask: null, object: null);
    return (mask: mask, object: await _cut(mask, selection, probe: probe));
  }

  Future<CutoutObject?> _cut(
    ConfidenceMask mask,
    CutoutSelection selection, {
    SelectionPoint? probe,
  }) => _renderer.cut(
    mask,
    cut: selection.cut,
    halfWidth: _engine.traits.halfWidth,
    seeds: selection.included,
    regions: selection.regions,
    inverted: selection.inverted,
    probe: probe,
  );

  void _set(CutoutState state) {
    _state = state;
    notifyListeners();
  }

  /// Shows [object] with [state]; the old one goes once listeners moved on.
  void _replaceObject(CutoutObject object, CutoutState state) {
    final old = _object;
    _object = object;
    _set(state);
    if (!identical(old, object)) old?.dispose();
  }

  void _letGo() {
    _run++;
    _cutting = false;
    _wanted.clear();
    _waiting.clear();
    _dragged = null;
    _kept = null;
    final object = _object;
    final picture = _picture;
    _object = null;
    _picture = null;
    _pixels = null;
    object?.dispose();
    picture?.dispose();
    unawaited(_engine.release());
  }

  /// Whether the user took the consent back: that needs no explanation.
  static bool _isWithdrawn(Object error) =>
      error is PlatformException && error.code == SegmentationEngine.noConsent;

  static bool _isFull(Object error) =>
      error is PlatformException &&
      error.code == SegmentationEngine.tooManyPoints;

  static CutoutNotice _failed(String reason) =>
      CutoutNotice.error('Failed to cut out object: $reason');

  static String _reason(Object error) =>
      error is PlatformException ? error.message ?? error.code : '$error';
}
