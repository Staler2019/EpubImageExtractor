import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/services/cutout_renderer.dart';
import 'package:epud_image_extractor/widgets/cutout_layer.dart';
import 'package:epud_image_extractor/widgets/lasso_stroke_painter.dart';

import '../helpers/cutout_fixture.dart';

const _primary = Color(0xFF0000FF);
const _onPrimary = Color(0xFFFFFFFF);

/// The middle 20 x 20 of a 100 x 100 picture.
Future<CutoutObject> middle({bool inverted = false}) async =>
    (await const CutoutRenderer().cut(
      ConfidenceMask(
        100,
        100,
        Uint8List.fromList([
          for (var y = 0; y < 100; y++)
            for (var x = 0; x < 100; x++)
              x >= 40 && x < 60 && y >= 40 && y < 60 ? 255 : 0,
        ]),
      ),
      cut: 0.4,
      halfWidth: 0.1,
      seeds: const [SelectionPoint.include(0.5, 0.5)],
      inverted: inverted,
    ))!;

void main() {
  late ui.Image picture;
  late CutoutObject object;

  setUp(() async {
    picture = await halvesImage(100, 100);
    object = await middle();
  });

  /// Draws the lifted object as the viewer does at [scale]; returns the colour
  /// at a screen position.
  Future<Color Function(double x, double y)> paint(
    Size box, {
    double scale = 1,
    List<SelectionPoint> markers = const [],
    bool inverted = false,
    CutoutObject? shown,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    CutoutPainter(
      picture: picture,
      object: shown ?? object,
      markers: markers,
      inverted: inverted,
      scale: scale,
      primary: _primary,
      onPrimary: _onPrimary,
    ).paint(canvas, box);
    final w = (box.width * scale).round();
    final image = await recorder.endRecording().toImage(
      w,
      (box.height * scale).round(),
    );
    final data = (await image.toByteData())!;
    return (x, y) {
      final i = (y.floor() * w + x.floor()) * 4;
      return Color.fromARGB(
        data.getUint8(i + 3),
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      );
    };
  }

  const dim = Color(0x66000000);
  const clear = Color(0x00000000);

  group('lifted', () {
    test('(a) the object keeps its colours, the rest is dimmed', () async {
      final at = await paint(const Size(100, 100));
      expect(at(45, 50), const Color(0xFFFF0000));
      expect(at(55, 50), const Color(0xFF00FF00));
      expect(at(10, 50), dim);
    });

    test('(b) the outline is 3 px wide', () async {
      final at = await paint(const Size(100, 100));
      expect(at(38, 50), _primary);
      expect(at(61, 50), _primary);
      expect(at(34, 50), dim);
      expect(at(65, 50), dim);
    });

    test('(c) the outline stays 3 px wide when zoomed in', () async {
      final at = await paint(const Size(100, 100), scale: 4);
      // The shape's edge is soft at this size.
      expect(at(158, 200).b, greaterThan(0.7));
      expect(at(154, 200), dim);
    });

    test('(d) beside the picture nothing is dimmed', () async {
      final at = await paint(const Size(100, 200));
      expect(at(50, 20), clear);
      expect(at(10, 100), dim);
      expect(at(45, 100), const Color(0xFFFF0000));
    });

    test('(e) added points are marked + or -, 9 px at any zoom', () async {
      for (final scale in [1.0, 2.0]) {
        final at = await paint(
          const Size(100, 100),
          scale: scale,
          markers: const [
            SelectionPoint.include(0.2, 0.2),
            SelectionPoint.exclude(0.8, 0.8),
          ],
        );
        final a = 20 * scale, b = 80 * scale;
        expect(at(a, a), _onPrimary, reason: '+ centre');
        expect(at(a, a - 3), _onPrimary, reason: '+ upright');
        expect(at(a - 3, a), _onPrimary, reason: '+ bar');
        expect(at(a + 6, a), _primary, reason: 'disc');
        expect(at(a + 11, a), dim, reason: 'beside the disc');
        expect(at(b - 3, b), _onPrimary, reason: '- bar');
        expect(at(b, b - 3), _primary, reason: '- has no upright');
      }
    });
  });

  group('inverted', () {
    late CutoutObject rest;
    setUp(() async => rest = await middle(inverted: true));

    test(
      '(i) the outline runs inside the hole, none round the picture',
      () async {
        final at = await paint(
          const Size(100, 200),
          shown: rest,
          inverted: true,
        );
        expect(at(41, 100), _primary);
        expect(at(50, 100), dim);
        expect(at(10, 100), const Color(0xFFFF0000));
        for (final y in [47.0, 49.0, 150.0, 152.0]) {
          expect(at(50, y), clear, reason: 'beside the picture, $y');
        }
      },
    );

    test('(j) an object at the border keeps its outline there', () async {
      final at = await paint(const Size(100, 200), shown: rest);
      expect(at(50, 48), _primary);
    });
  });

  test('(k) repaints when a marker turns or the object is inverted', () {
    CutoutPainter of(SelectionPoint marker, {bool inverted = false}) =>
        CutoutPainter(
          picture: picture,
          object: object,
          markers: [marker],
          inverted: inverted,
          scale: 1,
          primary: _primary,
          onPrimary: _onPrimary,
        );
    const plus = SelectionPoint.include(0.2, 0.2);
    const minus = SelectionPoint.exclude(0.2, 0.2);
    expect(of(plus).shouldRepaint(of(plus)), isFalse);
    expect(of(plus).shouldRepaint(of(minus)), isTrue);
    expect(of(plus).shouldRepaint(of(plus, inverted: true)), isTrue);
  });

  group('stroke', () {
    /// The colours down the middle of a 100 x 200 box, with a line drawn
    /// across the picture's middle.
    Future<Color Function(double x, double y)> drawn(double scale) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(scale);
      LassoStrokePainter(
        picture: picture,
        stroke: ValueNotifier(const [Offset(0.2, 0.5), Offset(0.8, 0.5)]),
        scale: scale,
        color: _primary,
      ).paint(canvas, const Size(100, 200));
      final w = (100 * scale).round();
      final image = await recorder.endRecording().toImage(w, 2 * w);
      final data = (await image.toByteData())!;
      return (x, y) {
        final i = (y.floor() * w + x.floor()) * 4;
        return Color.fromARGB(
          data.getUint8(i + 3),
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
      };
    }

    test('(l) it is 3 px wide at any zoom, on the picture', () async {
      for (final scale in [1.0, 2.0]) {
        final at = await drawn(scale);
        final y = 100 * scale;
        expect(at(50 * scale, y), _primary);
        expect(at(50 * scale, y + 2.5), clear);
        expect(at(50 * scale, y - 3), clear);
        expect(at(10 * scale, y), clear);
        expect(at(50 * scale, y + 1).a, greaterThan(0.4));
      }
    });

    testWidgets('(m) it is painted again when the line grows, alone', (
      tester,
    ) async {
      final stroke = ValueNotifier(const <Offset>[]);
      await tester.pumpWidget(
        MaterialApp(
          home: CutoutLayer(
            picture: picture,
            object: object,
            stroke: stroke,
            scale: 1,
          ),
        ),
      );
      Finder paint(bool Function(CustomPainter? p) of) =>
          find.byWidgetPredicate((w) => w is CustomPaint && of(w.painter));
      final line = tester.renderObject(paint((p) => p is LassoStrokePainter));
      final lifted = tester.renderObject(paint((p) => p is CutoutPainter));
      stroke.value = const [Offset(0.2, 0.5), Offset(0.8, 0.5)];
      expect(line.debugNeedsPaint, isTrue);
      // What needs painting is painted with all that shares its layer.
      expect(lifted.parent!.debugNeedsPaint, isFalse);
      await tester.pump();
    });
  });

  group('widget', () {
    Future<void> pump(WidgetTester tester, Widget layer) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 200, height: 400, child: layer),
        ),
      ),
    );

    testWidgets('(f) while analysing a spinner turns at the pressed point', (
      tester,
    ) async {
      await pump(
        tester,
        CutoutLayer(
          picture: picture,
          pressed: const SelectionPoint.include(0.25, 0.75),
          scale: 1,
        ),
      );
      final spinner = find.byType(CircularProgressIndicator);
      // The 200 x 200 picture starts at y = 100.
      expect(tester.getCenter(spinner), const Offset(50, 250));
      expect(tester.getSize(spinner), const Size(36, 36));
      expect(find.bySemanticsLabel('Finding object'), findsOneWidget);
    });

    testWidgets('(g) the spinner keeps its size when zoomed in', (
      tester,
    ) async {
      await pump(
        tester,
        Transform.scale(
          scale: 2,
          child: CutoutLayer(
            picture: picture,
            pressed: const SelectionPoint.include(0.5, 0.5),
            scale: 2,
          ),
        ),
      );
      final box = tester.getRect(find.byType(CircularProgressIndicator));
      expect(box.width, moreOrLessEquals(36));
    });

    testWidgets('(h) draws the markers it is given', (tester) async {
      const added = SelectionPoint.exclude(0.8, 0.8);
      await pump(
        tester,
        CutoutLayer(
          picture: picture,
          object: object,
          markers: const [added],
          scale: 1,
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final painter = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(CutoutLayer),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((p) => p.painter)
          .whereType<CutoutPainter>()
          .single;
      expect(painter.markers, [added]);
    });
  });
}
