import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/lasso_region.dart';
import 'package:epud_image_extractor/services/cutout_renderer.dart';
import 'package:epud_image_extractor/utils/lasso_snap.dart';

import '../helpers/cutout_fixture.dart';

Future<List<int>> pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  ))!;
  final i = (y * image.width + x) * 4;
  return [for (var c = 0; c < 4; c++) data.getUint8(i + c)];
}

Future<ui.Image> decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  return (await codec.getNextFrame()).image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const renderer = CutoutRenderer();

  group('workingSize', () {
    test('(a) a small picture keeps its size', () {
      expect(CutoutRenderer.workingSize(1240, 1760), (1240, 1760));
    });
    test('(b) the long side is brought down to 2048', () {
      expect(CutoutRenderer.workingSize(4096, 2048), (2048, 1024));
      expect(CutoutRenderer.workingSize(3000, 6000), (1024, 2048));
    });
    test('(c) the short side stays at least one pixel', () {
      expect(CutoutRenderer.workingSize(8192, 1), (2048, 1));
    });
  });

  test('(d) too many pixels are refused before any are read', () {
    expect(CutoutRenderer.isTooLarge(6000, 4000), isFalse);
    expect(CutoutRenderer.isTooLarge(6001, 4000), isTrue);
    expect(CutoutRenderer.isTooLarge(30000, 30000), isTrue);
  });

  test('(e) readPixels gives the picture at its working size', () async {
    final image = await halvesImage(4096, 8);
    final p = await renderer.readPixels(image);
    expect((p.width, p.height, p.rgba.length), (2048, 4, 2048 * 4 * 4));
    expect(p.rgba.sublist(0, 4), [255, 0, 0, 255]);
    expect(p.rgba.sublist(2047 * 4, 2048 * 4), [0, 255, 0, 255]);
  });

  test('(f) see-through parts are read as black', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final empty = await recorder.endRecording().toImage(2, 2);
    final p = await renderer.readPixels(empty);
    expect(p.rgba.sublist(0, 4), [0, 0, 0, 255]);
  });

  group('snap', () {
    test('(o) a part of the picture gives what the whole would', () async {
      final pixels = await renderer.readPixels(await halvesImage(200, 100));
      // Round the right half's middle, 3 px over the change of colour.
      const loop = [
        ui.Offset(97, 30),
        ui.Offset(150, 30),
        ui.Offset(150, 70),
        ui.Offset(97, 70),
      ];
      final whole = snapLassoToEdges(pixels.rgba, 200, 100, loop, band: 6);
      final snapped = await renderer.snap(pixels, [
        for (final p in loop) ui.Offset(p.dx / 200, p.dy / 100),
      ], band: 6);
      expect(snapped, hasLength(whole.length));
      for (final (i, p) in snapped.indexed) {
        expect(p.dx * 200, closeTo(whole[i].dx, 1e-6));
        expect(p.dy * 100, closeTo(whole[i].dy, 1e-6));
      }
      final middle = snapped.where((p) => (p.dy - 0.5).abs() < 0.1);
      final left = middle.map((p) => p.dx).reduce(math.min);
      expect(left * 200, closeTo(100, 2), reason: 'on the change of colour');
    });

    test('(p) nothing ends up beside the picture', () async {
      final pixels = await renderer.readPixels(await halvesImage(200, 100));
      final snapped = await renderer.snap(pixels, const [
        ui.Offset(0, 0),
        ui.Offset(0.485, 0),
        ui.Offset(0.485, 1),
        ui.Offset(0, 1),
      ], band: 16);
      for (final p in snapped) {
        expect(p.dx, inInclusiveRange(0, 1));
        expect(p.dy, inInclusiveRange(0, 1));
      }
    });
  });

  group('refine', () {
    /// Round the right half, well over the change of colour on its left.
    const loop = [
      ui.Offset(0.4, 0.1),
      ui.Offset(0.9, 0.1),
      ui.Offset(0.9, 0.9),
      ui.Offset(0.4, 0.9),
    ];

    test('(q) the part ends where the colour does', () async {
      final pixels = await renderer.readPixels(await halvesImage(200, 100));
      final lines = await renderer.refine(pixels, loop, reach: 24);
      final points = lines.expand((l) => l).toList();
      final left = points.map((p) => p.dx).reduce(math.min);
      expect(left * 200, closeTo(100, 1.5));
      for (final p in points) {
        expect(p.dx, inInclusiveRange(0, 1));
        expect(p.dy, inInclusiveRange(0, 1));
      }
    });

    test('(r) a part of a large picture is put where it was', () async {
      final pixels = await renderer.readPixels(await halvesImage(2000, 1000));
      final lines = await renderer.refine(pixels, const [
        ui.Offset(0.495, 0.7),
        ui.Offset(0.55, 0.7),
        ui.Offset(0.55, 0.8),
        ui.Offset(0.495, 0.8),
      ], reach: 20);
      final points = lines.expand((l) => l).toList();
      expect(points.map((p) => p.dx).reduce(math.min), closeTo(0.5, 0.001));
      final ys = points.map((p) => p.dy);
      expect(ys.reduce(math.min), closeTo(0.7, 0.021));
      expect(ys.reduce(math.max), closeTo(0.8, 0.021));
    });

    test('(t) a large picture is looked at smaller', () async {
      final pixels = await renderer.readPixels(await halvesImage(2000, 1000));
      final lines = await renderer.refine(pixels, loop, reach: 240);
      final points = lines.expand((l) => l).toList();
      expect(points.map((p) => p.dx).reduce(math.min), closeTo(0.5, 0.002));
      expect(points.map((p) => p.dx).reduce(math.max), closeTo(0.9, 0.121));
      final ys = points.map((p) => p.dy);
      expect(ys.reduce(math.min), lessThan(0.35));
      expect(ys.reduce(math.max), greaterThan(0.65));
    });

    test('(s) with nothing to tell apart it stays as drawn', () async {
      final pixels = await renderer.readPixels(await halvesImage(200, 100));
      const all = [
        ui.Offset(0, 0),
        ui.Offset(1, 0),
        ui.Offset(1, 1),
        ui.Offset(0, 1),
      ];
      expect(await renderer.refine(pixels, all, reach: 24), [all]);
    });
  });

  group('cut', () {
    // The left half is the object; the picture is twice the mask's size.
    ConfidenceMask leftHalf() => ConfidenceMask(
      4,
      4,
      Uint8List.fromList([for (var i = 0; i < 16; i++) i % 4 < 2 ? 255 : 0]),
    );

    test('(g) off the object there is nothing to lift', () async {
      expect(
        await renderer.cut(
          leftHalf(),
          cut: 0.4,
          halfWidth: 0.1,
          seeds: const [SelectionPoint.include(0.9, 0.5)],
        ),
        isNull,
      );
    });

    test('(h) the object comes with its opacity image and box', () async {
      final o = (await renderer.cut(
        leftHalf(),
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.5)],
      ))!;
      expect((o.alpha.width, o.alpha.height), (4, 4));
      expect(await pixel(o.alpha, 0, 0), [255, 255, 255, 255]);
      expect((await pixel(o.alpha, 3, 0))[3], 0);
      expect(o.bounds, const ui.Rect.fromLTRB(0, 0, 0.5, 1));
    });

    test('(l) inverted, the PNG holds the rest of the picture', () async {
      final picture = await halvesImage(400, 400);
      final o = (await renderer.cut(
        leftHalf(),
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.5)],
        inverted: true,
      ))!;
      expect(o.bounds, const ui.Rect.fromLTRB(0.5, 0, 1, 1));
      final png = await decode(await renderer.encodePng(picture, o));
      expect((png.width, png.height), (200, 400));
      expect(await pixel(png, 180, 200), [0, 255, 0, 255]);
    });

    test('(n) a region added is in the PNG', () async {
      final picture = await halvesImage(400, 400);
      final o = (await renderer.cut(
        leftHalf(),
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.5)],
        regions: [
          LassoRegion.of(PointMode.include, const [
            ui.Offset(0.5, 0),
            ui.Offset(1, 0),
            ui.Offset(1, 0.5),
            ui.Offset(0.5, 0.5),
          ]),
        ],
      ))!;
      final png = await decode(await renderer.encodePng(picture, o));
      expect((png.width, png.height), (400, 400));
      expect(await pixel(png, 350, 50), [0, 255, 0, 255]);
      expect((await pixel(png, 350, 350))[3], 0);
    });

    test('(m) tells how much of the probed spot is kept', () async {
      Future<int?> probed(
        SelectionPoint? probe, {
        bool inverted = false,
      }) async => (await renderer.cut(
        leftHalf(),
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.5)],
        inverted: inverted,
        probe: probe,
      ))!.probed;
      const inLeft = SelectionPoint.include(0.3, 0.9);
      expect(await probed(null), isNull);
      expect(await probed(inLeft), 255);
      expect(await probed(inLeft, inverted: true), 0);
      expect(await probed(const SelectionPoint.include(1, 1)), 0);
    });

    test('(i) the PNG is the object at the picture\'s own size', () async {
      final picture = await halvesImage(400, 400);
      final o = (await renderer.cut(
        leftHalf(),
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.5)],
      ))!;
      final png = await decode(await renderer.encodePng(picture, o));
      expect((png.width, png.height), (200, 400));
      expect(await pixel(png, 20, 200), [255, 0, 0, 255]);
    });

    test(
      '(k) an object off the corner is cropped from its own place',
      () async {
        final picture = await halvesImage(80, 80);
        final mask = ConfidenceMask(2, 2, Uint8List.fromList([0, 0, 0, 255]));
        final o = (await renderer.cut(
          mask,
          cut: 0.4,
          halfWidth: 0.1,
          seeds: const [SelectionPoint.include(0.9, 0.9)],
        ))!;
        final png = await decode(await renderer.encodePng(picture, o));
        expect((png.width, png.height), (40, 40));
        expect(await pixel(png, 39, 39), [0, 255, 0, 255]);
      },
    );

    test('(j) around the object the PNG is see-through', () async {
      final picture = await halvesImage(80, 80);
      // An L: the box holds a corner that is not the object.
      final mask = ConfidenceMask(2, 2, Uint8List.fromList([255, 0, 255, 255]));
      final o = (await renderer.cut(
        mask,
        cut: 0.4,
        halfWidth: 0.1,
        seeds: const [SelectionPoint.include(0.1, 0.1)],
      ))!;
      final png = await decode(await renderer.encodePng(picture, o));
      expect((png.width, png.height), (80, 80));
      expect((await pixel(png, 79, 0))[3], 0);
      expect((await pixel(png, 0, 79))[3], 255);
    });
  });
}
