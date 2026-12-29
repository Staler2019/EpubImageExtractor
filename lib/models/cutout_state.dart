import 'package:flutter/foundation.dart';

import 'confidence_mask.dart';
import 'cutout_selection.dart';

enum CutoutStatus {
  /// No cutout: the viewer behaves as usual.
  idle,

  /// The long press was taken; the engine is looking for the object.
  analysing,

  /// An object is lifted and can be refined.
  lifted,
}

/// Something to tell the user once.
@immutable
class CutoutNotice {
  const CutoutNotice.notFound()
    : message = 'No object found here',
      isError = false;

  /// A tap meant as [mode] did not change its spot. [areaLeft] tells whether
  /// the Area slider can still go the way that would help.
  const CutoutNotice.notTaken(PointMode mode, {required bool areaLeft})
    : message = mode == PointMode.include
          ? areaLeft
                ? 'Could not include this spot. Try a larger Area.'
                : 'Could not include this spot.'
          : areaLeft
          ? 'Could not exclude this spot. Try a smaller Area.'
          : 'Could not exclude this spot.',
      isError = false;
  const CutoutNotice.emptyLoop()
    : message = 'Draw a loop around the area.',
      isError = false;
  const CutoutNotice.loopAtEdge()
    : message = 'Start the loop farther from the edge.',
      isError = false;
  const CutoutNotice.tooManyPoints()
    : message = 'Too many points. Undo one to add another.',
      isError = false;
  const CutoutNotice.error(this.message) : isError = true;

  final String message;
  final bool isError;
}

/// A selection with the engine's mask for its points.
@immutable
class CutoutStep {
  const CutoutStep({required this.selection, required this.mask});

  final CutoutSelection selection;
  final ConfidenceMask mask;
}

/// The cutout of the picture on screen; replaced at each change.
@immutable
class CutoutState {
  const CutoutState._({
    required this.status,
    this.pressed,
    this.steps = const [],
    this.undone = const [],
    this.busy = false,
    this.notice,
  });

  const CutoutState.idle() : this._(status: CutoutStatus.idle);

  const CutoutState.analysing(SelectionPoint pressed)
    : this._(status: CutoutStatus.analysing, pressed: pressed);

  factory CutoutState.lifted(CutoutStep step) =>
      CutoutState._(status: CutoutStatus.lifted, steps: [step]);

  /// Back to idle, with the reason to show.
  const CutoutState.failure(CutoutNotice notice)
    : this._(status: CutoutStatus.idle, notice: notice);

  /// How many steps can be taken back.
  static const int maxUndo = 10;

  final CutoutStatus status;

  /// The point being worked on: the long-pressed one while analysing, a tapped
  /// one or a place in the region while that is added.
  final SelectionPoint? pressed;

  /// The steps so far, the one on screen last.
  final List<CutoutStep> steps;

  /// The steps taken back, the next one to redo last.
  final List<CutoutStep> undone;

  /// Whether a further step is being computed.
  final bool busy;

  final CutoutNotice? notice;

  bool get isActive => status != CutoutStatus.idle;
  bool get canUndo => steps.length > 1 && !busy;
  bool get canRedo => undone.isNotEmpty && !busy;
  bool get canInvert => current != null && !busy;
  CutoutStep? get current => steps.isEmpty ? null : steps.last;

  /// Adds [step], dropping the oldest one past [maxUndo]. Nothing can be redone
  /// after that.
  CutoutState push(CutoutStep step) {
    final all = [...steps, step];
    final extra = all.length - (maxUndo + 1);
    return CutoutState._(
      status: CutoutStatus.lifted,
      steps: extra > 0 ? all.sublist(extra) : all,
    );
  }

  CutoutState undo() => canUndo
      ? CutoutState._(
          status: CutoutStatus.lifted,
          steps: steps.sublist(0, steps.length - 1),
          undone: [...undone, steps.last],
        )
      : this;

  CutoutState redo() => canRedo
      ? CutoutState._(
          status: CutoutStatus.lifted,
          steps: [...steps, undone.last],
          undone: undone.sublist(0, undone.length - 1),
        )
      : this;

  /// The same steps with [busy], [pressed] and [notice] replaced.
  CutoutState copyWith({
    required bool busy,
    SelectionPoint? pressed,
    CutoutNotice? notice,
  }) => CutoutState._(
    status: status,
    pressed: pressed,
    steps: steps,
    undone: undone,
    busy: busy,
    notice: notice,
  );
}
