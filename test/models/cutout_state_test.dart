import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/cutout_state.dart';

void main() {
  CutoutStep step(double area) => CutoutStep(
    selection: CutoutSelection.first(
      const SelectionPoint.include(0.5, 0.5),
      cut: 0.4,
    ).withArea(area),
    mask: ConfidenceMask(1, 1, Uint8List(1)),
  );

  double area(CutoutState s) => s.current!.selection.area;

  test('(a) idle has nothing to show or undo', () {
    const s = CutoutState.idle();
    expect(s.isActive, isFalse);
    expect(s.canUndo, isFalse);
    expect(s.current, isNull);
    expect(s.notice, isNull);
  });

  test('(b) analysing is active and keeps the pressed point', () {
    const s = CutoutState.analysing(SelectionPoint.include(0.2, 0.3));
    expect(s.isActive, isTrue);
    expect(s.pressed, const SelectionPoint.include(0.2, 0.3));
    expect(s.canUndo, isFalse);
  });

  test('(c) a failure is idle with a notice', () {
    const s = CutoutState.failure(CutoutNotice.error('boom'));
    expect(s.status, CutoutStatus.idle);
    expect(s.notice!.isError, isTrue);
    expect(s.notice!.message, 'boom');
    expect(const CutoutNotice.notFound().isError, isFalse);
    expect(const CutoutNotice.notFound().message, 'No object found here');
  });

  test('(d) push adds a step, undo returns to the one before', () {
    var s = CutoutState.lifted(step(60));
    expect(s.canUndo, isFalse);
    s = s.push(step(50));
    expect(area(s), closeTo(50, 1e-9));
    expect(s.canUndo, isTrue);
    s = s.undo();
    expect(area(s), closeTo(60, 1e-9));
    expect(s.canUndo, isFalse);
  });

  test('(e) at most ten steps can be undone', () {
    var s = CutoutState.lifted(step(1));
    for (var i = 2; i <= 15; i++) {
      s = s.push(step(i.toDouble()));
    }
    var undone = 0;
    while (s.canUndo) {
      s = s.undo();
      undone++;
    }
    expect(undone, 10);
    expect(area(s), closeTo(5, 1e-9));
  });

  test('(f) undo with nothing to undo keeps the state', () {
    final s = CutoutState.lifted(step(60));
    expect(identical(s.undo(), s), isTrue);
  });

  test('(j) redo goes back to what undo left, step by step', () {
    var s = CutoutState.lifted(step(60)).push(step(50)).push(step(40));
    expect(s.canRedo, isFalse);
    expect(identical(s.redo(), s), isTrue);
    final last = s.current;
    s = s.undo().undo();
    expect(area(s), closeTo(60, 1e-9));
    expect(s.canRedo, isTrue);
    s = s.redo();
    expect(area(s), closeTo(50, 1e-9));
    s = s.redo();
    expect(s.current, same(last));
    expect(s.canRedo, isFalse);
    expect(s.canUndo, isTrue);
  });

  test('(k) a new step ends redo, a failed one does not', () {
    final s = CutoutState.lifted(step(60)).push(step(50)).undo();
    final busy = s.copyWith(busy: true);
    expect(busy.canRedo, isFalse, reason: 'a step is computed');
    final failed = busy.copyWith(
      busy: false,
      notice: const CutoutNotice.notFound(),
    );
    expect(failed.canRedo, isTrue);
    expect(area(failed.redo()), closeTo(50, 1e-9));
    expect(failed.push(step(30)).canRedo, isFalse);
  });

  test('(l) all ten undone steps can be redone', () {
    var s = CutoutState.lifted(step(1));
    for (var i = 2; i <= 15; i++) {
      s = s.push(step(i.toDouble()));
    }
    while (s.canUndo) {
      s = s.undo();
    }
    var redone = 0;
    while (s.canRedo) {
      s = s.redo();
      redone++;
    }
    expect(redone, 10);
    expect(area(s), closeTo(15, 1e-9));
  });

  test('(g) busy and notice are set without losing the steps', () {
    final s = CutoutState.lifted(step(60)).push(step(50));
    final busy = s.copyWith(busy: true);
    expect(busy.busy, isTrue);
    expect(busy.canUndo, isFalse, reason: 'no undo while a step is computed');
    final failed = busy.copyWith(
      busy: false,
      notice: const CutoutNotice.error('x'),
    );
    expect(area(failed), closeTo(50, 1e-9));
    expect(failed.canUndo, isTrue);
    expect(failed.push(step(40)).notice, isNull);
  });

  test('(i) a mask is looked up by fractions of its size', () {
    final mask = ConfidenceMask(2, 2, Uint8List.fromList([1, 2, 3, 4]));
    expect(mask.confidenceAt(0, 0), 1);
    expect(mask.confidenceAt(0.5, 0.49), 2);
    expect(mask.confidenceAt(0.49, 0.5), 3);
    expect(mask.confidenceAt(1, 1), 4);
    for (final bad in [-0.01, 1.01]) {
      expect(mask.confidenceAt(bad, 0), isNull);
      expect(mask.confidenceAt(0, bad), isNull);
    }
  });

  test('(h) a mask whose length is not width times height is refused', () {
    expect(() => ConfidenceMask(2, 2, Uint8List(3)), throwsArgumentError);
    expect(() => ConfidenceMask(0, 2, Uint8List(0)), throwsArgumentError);
  });
}
