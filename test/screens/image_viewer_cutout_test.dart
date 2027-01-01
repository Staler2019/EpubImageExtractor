import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/segmentation_consent.dart';
import 'package:epud_image_extractor/providers/cutout_providers.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/services/segmentation_engine.dart';
import 'package:epud_image_extractor/widgets/cutout_consent_dialogs.dart';
import 'package:epud_image_extractor/widgets/cutout_layer.dart';
import 'package:epud_image_extractor/widgets/cutout_panel.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

import '../helpers/cutout_fixture.dart';

class _Selector implements DirectorySelector {
  String? result = '/out';

  @override
  Future<String?> selectDirectory(BuildContext context) async => result;
}

class _Repository extends EpubRepository {
  final saved = <BookImage>[];
  Object? error;

  @override
  Future<String> saveImage(BookImage image, String directoryPath) async {
    final e = error;
    if (e != null) throw e;
    saved.add(image);
    return '$directoryPath/${image.name}';
  }
}

class _Book extends EpubNotifier {
  _Book(this.images);

  final List<BookImage> images;

  @override
  EpubState build() => EpubState(
    selectedBook: BookModel(title: 'T', author: 'A', filePath: '/x.epub'),
    extraction: ExtractionResult.success(images: images),
  );
}

/// 200 x 200, red left, green right: the fake engine finds the half pressed.
late Uint8List halves;

/// 128 x 128: too small to cut.
late Uint8List small;

BookImage picture(String name, [Uint8List? data]) => BookImage(
  id: name,
  name: name,
  mimeType: 'image/png',
  data: data ?? halves,
);

final panel = find.byType(CutoutPanel);
final layer = find.byType(CutoutLayer);
final spinner = find.byType(CircularProgressIndicator);
final viewer = find.byType(ImageViewerScreen);
Finder inPanel(Finder f) => find.descendant(of: panel, matching: f);

/// Lets the engine, the background isolate and the raster thread answer until
/// [done].
Future<void> until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 2000 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'still waiting');
}

/// Gives work that should not happen the time to happen.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

Future<void> press(WidgetTester tester, Offset at, {int ms = 500}) async {
  final g = await tester.startGesture(at);
  await tester.pump(Duration(milliseconds: ms));
  await g.up(timeStamp: Duration(milliseconds: ms));
  await tester.pump();
}

/// Waits a message's 4 seconds, which start once it has slid in.
Future<void> messageGone(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

bool barsHidden(WidgetTester tester) => tester
    .widget<IgnorePointer>(
      find
          .descendant(
            of: find.byKey(const Key('viewer-top-bar')),
            matching: find.byType(IgnorePointer),
          )
          .first,
    )
    .ignoring;

bool enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).enabled;
Finder get saveButton => inPanel(
  find.byWidgetPredicate((w) => w is ButtonStyleButton && w is FilledButton),
);
bool isLifted(WidgetTester t) =>
    panel.evaluate().isNotEmpty && enabled(t, saveButton);
IconButton undoButton(WidgetTester t) =>
    t.widget<IconButton>(inPanel(find.widgetWithIcon(IconButton, Icons.undo)));
IconButton redoButton(WidgetTester t) =>
    t.widget<IconButton>(inPanel(find.widgetWithIcon(IconButton, Icons.redo)));

IconButton invertButton(WidgetTester t) => t.widget<IconButton>(
  inPanel(find.widgetWithIcon(IconButton, Icons.swap_horiz)),
);

Matrix4 pageTransform(WidgetTester tester) => tester
    .widget<Transform>(find.byKey(const Key('viewer-current-transform')))
    .transform;

double pagePixels(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.position.pixels;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<Uint8List> png(int side) async {
      final image = await halvesImage(side, side);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }

    halves = await png(200);
    small = await png(128);
  });

  late FakeSegmentationEngine engine;
  late _Selector selector;
  late _Repository repository;
  late int closed;
  late List<int> indexes;

  setUp(() {
    engine = FakeSegmentationEngine();
    selector = _Selector();
    repository = _Repository();
    closed = 0;
    indexes = [];
  });

  Future<void> openViewer(
    WidgetTester tester, {
    List<BookImage>? images,
    SegmentationEngine? on,
    int index = 0,
    bool wait = true,
  }) async {
    tester.view.physicalSize = const Size(400, 856);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerScreen(
          images:
              images ??
              [picture('a.png'), picture('b.png', Uint8List.fromList(halves))],
          initialIndex: index,
          directorySelector: selector,
          repository: repository,
          segmentationEngine: on ?? engine,
          onIndexChanged: indexes.add,
          onClose: () => closed++,
        ),
      ),
    );
    if (wait) await settle(tester);
  }

  /// A place on the first picture, in fractions; the picture is as wide as the
  /// 400 px window and centred in the picture area.
  Offset on(WidgetTester tester, double x, double y) {
    final area = tester.getRect(find.byKey(const Key('viewer-picture-area')));
    return Offset(400 * x, area.center.dy - 200 + 400 * y);
  }

  Future<void> lift(WidgetTester tester, {double x = 0.25}) async {
    await press(tester, on(tester, x, 0.5));
    await until(tester, () => isLifted(tester));
  }

  group('long press', () {
    testWidgets('(a) held 500 ms, the object under it is lifted', (
      tester,
    ) async {
      await openViewer(tester);
      final g = await tester.startGesture(on(tester, 0.75, 0.5));
      await tester.pump(const Duration(milliseconds: 499));
      expect(panel, findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(panel, findsOneWidget);
      expect(spinner, findsOneWidget);
      expect(tester.getCenter(spinner), on(tester, 0.75, 0.5));
      await until(tester, () => isLifted(tester));
      expect(spinner, findsNothing);
      expect(tester.widget<CutoutLayer>(layer).object, isNotNull);
      expect(engine.asked, [
        [const SelectionPoint.include(0.75, 0.5)],
      ]);
      await g.up(timeStamp: const Duration(milliseconds: 600));
      await settle(tester);
      expect(barsHidden(tester), isFalse);
      expect(engine.asked, hasLength(1));
    });

    testWidgets('(b) released at 400 ms it is a tap', (tester) async {
      await openViewer(tester);
      await press(tester, on(tester, 0.25, 0.5), ms: 400);
      await tester.pump(const Duration(milliseconds: 500));
      expect(barsHidden(tester), isTrue);
      expect(panel, findsNothing);
      expect(engine.loads, 0);
    });

    testWidgets('(c) moving, a second finger or another button is no press', (
      tester,
    ) async {
      await openViewer(tester);
      final at = on(tester, 0.25, 0.5);

      final moved = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 100));
      await moved.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(seconds: 1));
      expect(panel, findsNothing, reason: 'moved');
      await moved.up();
      await tester.pumpAndSettle();

      final one = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 100));
      final two = await tester.startGesture(
        at + const Offset(80, 0),
        pointer: 990,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(panel, findsNothing, reason: 'second finger');
      await one.up();
      await two.up();
      await tester.pumpAndSettle();

      final right = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(panel, findsNothing, reason: 'right button');
      await right.up();
      expect(engine.loads, 0);
    });

    testWidgets('(d) beside the picture, or on a small one, does nothing', (
      tester,
    ) async {
      await openViewer(tester, images: [picture('a.png')]);
      await press(tester, on(tester, 0.5, -0.05));
      expect(panel, findsNothing);

      await tester.pumpWidget(const SizedBox());
      await openViewer(tester, images: [picture('s.png', small)]);
      await press(tester, on(tester, 0.5, 0.5));
      expect(panel, findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(engine.loads, 0);
    });

    testWidgets('(e) zoomed and panned, it still means the point pressed', (
      tester,
    ) async {
      await openViewer(tester);
      final mid = on(tester, 0.5, 0.5);
      final a = await tester.startGesture(mid - const Offset(50, 0));
      final b = await tester.startGesture(
        mid + const Offset(50, 0),
        pointer: 991,
      );
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-10, 3));
        await b.moveBy(const Offset(10, 3));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      final m = pageTransform(tester).storage;
      expect(m[0], greaterThan(1.5));
      final area = tester.getRect(find.byKey(const Key('viewer-picture-area')));
      final at = area.center + const Offset(60, -40);
      final local = (at - area.topLeft - Offset(m[12], m[13])) / m[0];
      final top = (area.height - 400) / 2;

      await press(tester, at);
      await until(tester, () => isLifted(tester));
      final p = engine.asked.single.single;
      expect(p.x, moreOrLessEquals(local.dx / 400, epsilon: 1e-6));
      expect(p.y, moreOrLessEquals((local.dy - top) / 400, epsilon: 1e-6));
    });
  });

  group('unsupported', () {
    final cases = <String, SegmentationEngine Function()>{
      'no engine': () => const UnsupportedSegmentationEngine(),
      'the engine says no': () => FakeSegmentationEngine(supported: false),
      'no native side': () =>
          MethodChannelSegmentationEngine(EngineTraits.apple),
      'no answer yet': _SilentEngine.new,
    };
    for (final MapEntry(key: name, value: make) in cases.entries) {
      testWidgets('(f) $name: a long press does nothing', (tester) async {
        await openViewer(tester, on: make());
        await press(tester, on(tester, 0.25, 0.5));
        await settle(tester);
        expect(panel, findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(barsHidden(tester), isFalse);

        // Nor does it on a picture that cannot be read.
        await tester.pumpWidget(const SizedBox());
        final broken = picture('x.png', Uint8List.fromList([1, 2, 3, 4]));
        await openViewer(tester, on: make(), images: [broken]);
        await press(tester, on(tester, 0.25, 0.5));
        await settle(tester);
        expect(find.byType(SnackBar), findsNothing);
      });
    }
  });

  group('while lifted', () {
    testWidgets('(g) no swipe turns the page or closes the viewer', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      final at = on(tester, 0.5, 0.5);
      await tester.flingFrom(at, const Offset(-250, 0), 1500);
      await tester.pumpAndSettle();
      await tester.flingFrom(at, const Offset(0, 250), 1500);
      await tester.pumpAndSettle();
      expect(pagePixels(tester), 0);
      expect(pageTransform(tester).storage[13], 0);
      expect(closed, 0);
      expect(indexes, isEmpty);
      expect(isLifted(tester), isTrue);
      expect(engine.asked, hasLength(1));
    });

    testWidgets('(h) it can be zoomed and panned, not past the edge', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      final mid = on(tester, 0.5, 0.5);
      final a = await tester.startGesture(mid - const Offset(50, 0));
      final b = await tester.startGesture(
        mid + const Offset(50, 0),
        pointer: 992,
      );
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final scale = pageTransform(tester).storage[0];
      expect(scale, greaterThan(1.5));
      expect(tester.widget<CutoutLayer>(layer).scale, scale);

      Future<void> pull(Offset by) async {
        final one = await tester.startGesture(mid - const Offset(50, 0));
        final two = await tester.startGesture(
          mid + const Offset(50, 0),
          pointer: 994,
        );
        for (var i = 0; i < 10; i++) {
          await one.moveBy(by / 10);
          await two.moveBy(by / 10);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await one.up();
        await two.up();
        await tester.pumpAndSettle();
      }

      final place = pageTransform(tester).storage[12];
      await tester.flingFrom(mid, const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(pageTransform(tester).storage[12], place, reason: 'one finger');

      for (var i = 0; i < 4; i++) {
        await pull(const Offset(-300, 0));
      }
      expect(pageTransform(tester).storage[12], 400 - 400 * scale);
      expect(pagePixels(tester), 0);
      expect(indexes, isEmpty);
      expect(isLifted(tester), isTrue);
    });

    testWidgets('(x) lifted while pulling at the edge, it is not swiped away', (
      tester,
    ) async {
      await openViewer(tester);
      final mid = on(tester, 0.5, 0.5);
      final a = await tester.startGesture(mid - const Offset(50, 0));
      final b = await tester.startGesture(
        mid + const Offset(50, 0),
        pointer: 993,
      );
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      final m = pageTransform(tester).storage;
      final toEdge = 400 - 400 * m[0] - m[12];
      final pan = await tester.startGesture(mid);
      await pan.moveBy(Offset(toEdge, 0));
      await pan.up();
      await tester.pumpAndSettle();
      expect(pageTransform(tester).storage[12], 400 - 400 * m[0]);
      expect(pagePixels(tester), 0);

      // A finger is never quite still: this pulls at the edge.
      final press = await tester.startGesture(mid);
      await press.moveBy(const Offset(-4, 0));
      await tester.pump(const Duration(milliseconds: 500));
      await press.up(timeStamp: const Duration(milliseconds: 500));
      await until(tester, () => isLifted(tester));
      expect(pagePixels(tester), 0);

      await tester.flingFrom(mid, const Offset(-200, 0), 1500);
      await tester.pumpAndSettle();
      expect(pagePixels(tester), 0);
      expect(indexes, isEmpty);
      expect(isLifted(tester), isTrue);
    });

    testWidgets('(i) a tap adds a point of the chosen kind', (tester) async {
      await openViewer(tester);
      await lift(tester);
      await tester.tapAt(on(tester, 0.75, 0.25));
      await tester.pump();
      await until(tester, () => engine.asked.length == 2 && isLifted(tester));
      expect(engine.asked.last.last, const SelectionPoint.include(0.75, 0.25));

      await tester.tap(find.text('Exclude'));
      await tester.pump();
      await tester.tapAt(on(tester, 0.25, 0.75));
      await tester.pump();
      await until(tester, () => engine.asked.length == 3 && isLifted(tester));
      expect(engine.asked.last.last, const SelectionPoint.exclude(0.25, 0.75));
      expect(tester.widget<CutoutLayer>(layer).markers, const [
        SelectionPoint.include(0.75, 0.25),
        SelectionPoint.exclude(0.25, 0.75),
      ]);

      // 25 px above the picture.
      await tester.tapAt(on(tester, 0.5, 0) - const Offset(0, 25));
      await settle(tester);
      expect(engine.asked, hasLength(3));
      expect(barsHidden(tester), isFalse);
    });

    testWidgets('(an) a tap at the edge, where Back is swiped, adds a point', (
      tester,
    ) async {
      await openViewer(tester);
      tester.view.systemGestureInsets = const FakeViewPadding(
        left: 30,
        right: 30,
      );
      await tester.pump();
      await lift(tester);
      for (final (i, x) in [0.01, 0.99].indexed) {
        await tester.tapAt(on(tester, x, 0.25));
        await tester.pump();
        await until(
          tester,
          () => engine.asked.length == i + 2 && isLifted(tester),
        );
        expect(engine.asked.last.last, SelectionPoint.include(x, 0.25));
      }
    });

    testWidgets('(ap) a tap just beside the picture means its edge', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      await tester.tapAt(on(tester, 0.75, 1) + const Offset(0, 23));
      await tester.pump();
      await until(tester, () => engine.asked.length == 2 && isLifted(tester));
      expect(engine.asked.last.last, const SelectionPoint.include(0.75, 1));
    });

    testWidgets('(aq) a spinner turns at the tap until it is done', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      await tester.tapAt(on(tester, 0.75, 0.25));
      await tester.pump();
      expect(tester.getCenter(spinner), on(tester, 0.75, 0.25));
      expect(tester.widget<CutoutLayer>(layer).object, isNotNull);
      slow.complete(engine.half(const [SelectionPoint.include(0.75, 0.25)]));
      await until(tester, () => isLifted(tester));
      expect(spinner, findsNothing);
    });

    testWidgets('(ao) a swipe from there, or one the system takes, does not', (
      tester,
    ) async {
      await openViewer(tester);
      tester.view.systemGestureInsets = const FakeViewPadding(left: 30);
      await tester.pump();
      await lift(tester);
      final edge = on(tester, 0.01, 0.25);
      final swipe = await tester.startGesture(edge);
      await swipe.moveBy(const Offset(60, 0));
      await swipe.up();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing, reason: 'nothing drawn');
      final taken = await tester.startGesture(edge);
      await taken.cancel();
      await settle(tester);
      expect(engine.asked, hasLength(1));
      expect(pagePixels(tester), 0);
      expect(isLifted(tester), isTrue);
    });

    testWidgets('(j) Area recuts, Undo goes back and Redo forth', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      expect(undoButton(tester).onPressed, isNull);
      double area() =>
          tester.widget<Slider>(inPanel(find.byType(Slider))).value;
      Rect box() => tester.widget<CutoutLayer>(layer).object!.bounds;
      final before = (area(), box());

      await tester.drag(inPanel(find.byType(Slider)), const Offset(-150, 0));
      await until(tester, () => undoButton(tester).onPressed != null);
      expect(area(), lessThan(before.$1));
      expect(box(), isNot(before.$2));
      final after = (area(), box());
      expect(redoButton(tester).onPressed, isNull);

      await tester.tap(inPanel(find.byTooltip('Undo')));
      await until(tester, () => box() == before.$2);
      expect(area(), before.$1);

      await tester.tap(inPanel(find.byTooltip('Redo')));
      await until(tester, () => box() == after.$2);
      expect(area(), after.$1);
      expect(redoButton(tester).onPressed, isNull);
    });

    testWidgets('(ar) Invert keeps the rest; Include still means keep', (
      tester,
    ) async {
      await openViewer(tester);
      final late = Completer<void>();
      engine.answer = (points) async {
        await late.future;
        return engine.half(points);
      };
      await press(tester, on(tester, 0.25, 0.5));
      expect(invertButton(tester).onPressed, isNull);
      late.complete();
      await until(tester, () => isLifted(tester));
      await tester.tapAt(on(tester, 0.25, 0.75));
      await tester.pump();
      expect(invertButton(tester).onPressed, isNull, reason: 'busy');
      await until(tester, () => isLifted(tester));
      CutoutLayer shown() => tester.widget<CutoutLayer>(layer);
      expect(shown().object!.bounds, const Rect.fromLTRB(0, 0, 0.5, 1));
      expect(shown().inverted, isFalse);

      await tester.tap(inPanel(find.byTooltip('Invert')));
      await until(tester, () => shown().inverted && isLifted(tester));
      expect(shown().object!.bounds, const Rect.fromLTRB(0.5, 0, 1, 1));
      expect(shown().markers, const [SelectionPoint.exclude(0.25, 0.75)]);
      expect(tester.widget<CutoutPanel>(panel).mode, PointMode.include);

      engine.answer = (points) => ConfidenceMask(
        200,
        200,
        Uint8List.fromList([
          for (var i = 0; i < 40000; i++) i % 200 < 60 ? 255 : 0,
        ]),
      );
      await tester.tapAt(on(tester, 0.4, 0.25));
      await tester.pump();
      await until(
        tester,
        () => shown().markers.length == 2 && isLifted(tester),
      );
      expect(shown().markers.last, const SelectionPoint.include(0.4, 0.25));
      expect(shown().object!.bounds.left, 0.3);
    });

    group('drawing', () {
      CutoutLayer shown(WidgetTester tester) =>
          tester.widget<CutoutLayer>(layer);
      List<Offset> line(WidgetTester tester) => shown(tester).stroke!.value;

      Future<int> alphaAt(WidgetTester tester, double x, double y) async {
        final image = shown(tester).object!.alpha;
        final data = (await tester.runAsync(image.toByteData))!;
        final at = (y * image.height).floor() * image.width;
        return data.getUint8((at + (x * image.width).floor()) * 4 + 3);
      }

      /// The corners of a box, back to the first.
      List<Offset> corners(
        WidgetTester t,
        double l,
        double u,
        double r,
        double b,
      ) => [
        on(t, l, u),
        on(t, r, u),
        on(t, r, b),
        on(t, l, b),
        on(t, l, u + 0.02),
      ];

      Future<void> follow(TestGesture finger, List<Offset> way) async {
        for (final p in way) {
          await finger.moveTo(p);
        }
      }

      Future<void> draw(
        WidgetTester tester,
        List<Offset> way, {
        PointerDeviceKind kind = PointerDeviceKind.touch,
        int buttons = kPrimaryButton,
      }) async {
        final finger = await tester.startGesture(
          way.first,
          kind: kind,
          buttons: buttons,
        );
        await follow(finger, way.skip(1).toList());
        await finger.up();
        await tester.pump();
      }

      testWidgets(
        '(as) Exclude and a loop take a part away, a tap still adds',
        (tester) async {
          await openViewer(tester);
          await lift(tester);
          await tester.tap(find.text('Exclude'));
          await tester.pump();
          expect(await alphaAt(tester, 0.2, 0.2), 255);
          await draw(tester, corners(tester, 0.1, 0.1, 0.3, 0.3));
          expect(line(tester), isEmpty);
          expect(
            tester.getCenter(spinner).dx,
            closeTo(on(tester, 0.2, 0).dx, 1),
          );
          expect(
            tester.getCenter(spinner).dy,
            closeTo(on(tester, 0, 0.2).dy, 8),
          );
          await until(tester, () => isLifted(tester));
          expect(await alphaAt(tester, 0.2, 0.2), 0);
          expect(await alphaAt(tester, 0.4, 0.2), 255);
          expect(shown(tester).markers.single.mode, PointMode.exclude);
          expect(engine.asked, hasLength(1));
          expect(find.byType(SnackBar), findsNothing);

          await tester.tap(find.text('Include'));
          await tester.pump();
          await tester.tapAt(on(tester, 0.4, 0.7));
          await tester.pump();
          await until(
            tester,
            () => engine.asked.length == 2 && isLifted(tester),
          );
          expect(shown(tester).markers, hasLength(2));
          expect(await alphaAt(tester, 0.2, 0.2), 0);
          expect(find.byType(SnackBar), findsNothing);

          await tester.tap(inPanel(find.byTooltip('Undo')));
          await until(tester, () => shown(tester).markers.length == 1);
          await tester.tap(inPanel(find.byTooltip('Undo')));
          await until(tester, () => shown(tester).markers.isEmpty);
          expect(await alphaAt(tester, 0.2, 0.2), 255);
        },
      );

      testWidgets('(at) the line starts where the finger came down', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final way = corners(tester, 0.2, 0.2, 0.4, 0.4);
        final finger = await tester.startGesture(way.first);
        await finger.moveBy(const Offset(kTouchSlop - 1, 0));
        expect(line(tester), isEmpty, reason: 'may still be a tap');
        await follow(finger, way.skip(1).toList());
        expect(line(tester).first.dx, closeTo(0.2, 1e-9));
        expect(line(tester).first.dy, closeTo(0.2, 1e-9));
        expect(line(tester).last.dy, closeTo(0.22, 1e-9));
        // It stays on the picture.
        await finger.moveTo(on(tester, 0.4, 1.2));
        expect(line(tester).last, const Offset(0.4, 1));
        await finger.moveTo(way.first);
        await finger.up();
        await tester.pump();
        expect(line(tester), isEmpty);
        await until(tester, () => isLifted(tester));
      });

      testWidgets('(au) what is no loop is told and changes nothing', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final before = shown(tester).object;
        await draw(tester, [on(tester, 0.1, 0.5), on(tester, 0.7, 0.6)]);
        expect(find.text('Draw a loop around the area.'), findsOneWidget);
        expect(shown(tester).object, same(before));
        expect(undoButton(tester).onPressed, isNull);
      });

      final spoilers =
          <String, Future<void> Function(WidgetTester, TestGesture)>{
            'a second finger': (tester, finger) async {
              final other = await tester.startGesture(
                on(tester, 0.7, 0.7),
                pointer: 995,
              );
              await other.up();
            },
            'the system taking the touch': (tester, finger) => finger.cancel(),
            'another size': (tester, finger) async {
              tester.view.physicalSize = const Size(500, 856);
              await tester.pump();
              await tester.pump();
            },
          };
      for (final MapEntry(key: name, value: spoil) in spoilers.entries) {
        testWidgets('(av) $name ends the line without a step', (tester) async {
          await openViewer(tester);
          await lift(tester);
          final before = shown(tester).object;
          final way = corners(tester, 0.1, 0.1, 0.4, 0.4);
          final finger = await tester.startGesture(way.first);
          await follow(finger, way.skip(1).toList());
          expect(line(tester), isNotEmpty);
          await spoil(tester, finger);
          await tester.pump();
          expect(line(tester), isEmpty);
          if (name != 'the system taking the touch') {
            await follow(finger, way);
            expect(line(tester), isEmpty, reason: 'the finger still down');
            await finger.up();
          }
          await settle(tester);
          expect(shown(tester).object, same(before));
          expect(undoButton(tester).onPressed, isNull);
          expect(find.byType(SnackBar), findsNothing);
        });
      }

      testWidgets('(aw) Close ends the line; the finger draws no more', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final way = corners(tester, 0.1, 0.1, 0.4, 0.4);
        final finger = await tester.startGesture(way.first);
        await follow(finger, way.skip(1).toList());
        tester.widget<CutoutPanel>(panel).onClose();
        await tester.pump();
        await follow(finger, way);
        await finger.up();
        await settle(tester);
        expect(layer, findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        await lift(tester);
        expect(line(tester), isEmpty);
      });

      testWidgets('(ax) the touch that lifts the object does not draw', (
        tester,
      ) async {
        await openViewer(tester);
        final way = corners(tester, 0.1, 0.1, 0.4, 0.4);
        final finger = await tester.startGesture(way.first);
        await tester.pump(const Duration(milliseconds: 500));
        await until(tester, () => isLifted(tester));
        await follow(finger, way.skip(1).toList());
        expect(line(tester), isEmpty);
        await finger.up();
        await settle(tester);
        expect(undoButton(tester).onPressed, isNull);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('(bc) nor does one begun while the object is looked for', (
        tester,
      ) async {
        await openViewer(tester);
        final late = Completer<void>();
        engine.answer = (points) async {
          await late.future;
          return engine.half(points);
        };
        await press(tester, on(tester, 0.25, 0.5));
        final way = corners(tester, 0.1, 0.1, 0.4, 0.4);
        final finger = await tester.startGesture(way.first);
        await follow(finger, way.skip(1).toList());
        expect(line(tester), isEmpty);
        late.complete();
        await until(tester, () => isLifted(tester));
        await follow(finger, way);
        expect(line(tester), isEmpty);
        await finger.up();
        await settle(tester);
        expect(undoButton(tester).onPressed, isNull);
      });

      testWidgets(
        '(ay) not from where Back is swiped, nor beside the picture',
        (tester) async {
          await openViewer(tester);
          tester.view.systemGestureInsets = const FakeViewPadding(
            left: 30,
            right: 30,
          );
          await tester.pump();
          await lift(tester);
          for (final from in [
            on(tester, 0.05, 0.1),
            on(tester, 0.95, 0.1),
            on(tester, 0.3, 0) - const Offset(0, 25),
          ]) {
            final finger = await tester.startGesture(from);
            await follow(finger, corners(tester, 0.1, 0.1, 0.4, 0.4));
            expect(line(tester), isEmpty, reason: '$from');
            await finger.up();
          }
          await settle(tester);
          expect(undoButton(tester).onPressed, isNull);

          final from = on(tester, 0.3, 0) - const Offset(0, 23);
          final finger = await tester.startGesture(from);
          await follow(finger, corners(tester, 0.1, 0.1, 0.4, 0.4));
          expect(line(tester).first, const Offset(0.3, 0));
          await finger.cancel();
          await tester.pump();
        },
      );

      group('from where Back is swiped', () {
        final hint = find.text('Start the loop farther from the edge.');

        Future<List<Offset>> open(WidgetTester tester) async {
          await openViewer(tester);
          tester.view.systemGestureInsets = const FakeViewPadding(left: 30);
          await tester.pump();
          await lift(tester);
          return corners(tester, 0.02, 0.1, 0.4, 0.4);
        }

        testWidgets('(bl) a loop is told to start farther in', (tester) async {
          final way = await open(tester);
          final finger = await tester.startGesture(way.first);
          await follow(finger, way.skip(1).toList());
          expect(line(tester), isEmpty);
          expect(hint, findsNothing, reason: 'not done yet');
          await finger.up();
          await tester.pump();
          expect(hint, findsOneWidget);
          await settle(tester);
          expect(undoButton(tester).onPressed, isNull);

          // One begun farther in is a step as ever.
          await draw(tester, corners(tester, 0.2, 0.1, 0.4, 0.4));
          await until(tester, () => undoButton(tester).onPressed != null);
        });

        for (final MapEntry(key: name, value: spoil) in spoilers.entries) {
          testWidgets('(bm) not after $name', (tester) async {
            final way = await open(tester);
            final finger = await tester.startGesture(way.first);
            await follow(finger, way.skip(1).toList());
            await spoil(tester, finger);
            await tester.pump();
            if (name != 'the system taking the touch') {
              await follow(finger, way);
              await finger.up();
            }
            await settle(tester);
            expect(find.byType(SnackBar), findsNothing);
            expect(undoButton(tester).onPressed, isNull);
          });
        }

        testWidgets('(bn) a tap that rolls a little only adds its point', (
          tester,
        ) async {
          final from = (await open(tester)).first;
          await draw(tester, [
            from,
            from + const Offset(8, 0),
            from + const Offset(8, 8),
            from + const Offset(0, 8),
            from + const Offset(0, 1),
          ]);
          await until(
            tester,
            () => engine.asked.length == 2 && isLifted(tester),
          );
          expect(shown(tester).markers, hasLength(1));
          expect(find.byType(SnackBar), findsNothing);
        });
      });

      testWidgets('(az) a mouse draws with its main button only', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final way = corners(tester, 0.1, 0.1, 0.4, 0.4);
        await draw(
          tester,
          way,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await settle(tester);
        expect(undoButton(tester).onPressed, isNull);
        await draw(tester, way, kind: PointerDeviceKind.mouse);
        await until(tester, () => undoButton(tester).onPressed != null);
        expect(shown(tester).markers, hasLength(1));
      });

      for (final (kind, kept) in [
        (PointerDeviceKind.touch, true),
        (PointerDeviceKind.mouse, false),
        (PointerDeviceKind.stylus, false),
      ]) {
        testWidgets(
          '(bk) a ${kind.name} ${kept ? 'may be' : 'is not'} far off',
          (tester) async {
            await openViewer(tester);
            await lift(tester);
            await tester.tap(find.text('Exclude'));
            await tester.pump();
            // Round the other half, 10 px over the change of colour.
            final over = const Offset(10, 0);
            final way = corners(tester, 0.5, 0.2, 0.9, 0.8);
            await draw(tester, [
              for (final p in way) p.dx < on(tester, 0.6, 0).dx ? p - over : p,
            ], kind: kind);
            await until(tester, () => undoButton(tester).onPressed != null);
            final width = on(tester, 1, 0).dx - on(tester, 0, 0).dx;
            expect(await alphaAt(tester, 0.5 - 4 / width, 0.5), kept ? 255 : 0);
          },
        );
      }

      testWidgets('(ba) zoomed in, one finger draws where it is seen', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final mid = on(tester, 0.5, 0.5);
        final a = await tester.startGesture(mid - const Offset(50, 0));
        final b = await tester.startGesture(
          mid + const Offset(50, 0),
          pointer: 996,
        );
        for (var i = 0; i < 10; i++) {
          await a.moveBy(const Offset(-5, 0));
          await b.moveBy(const Offset(5, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await b.up();
        // The finger left still moves the picture, and draws nothing.
        final before = pageTransform(tester).storage[12];
        for (var i = 0; i < 5; i++) {
          await a.moveBy(const Offset(10, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(pageTransform(tester).storage[12], greaterThan(before));
        expect(line(tester), isEmpty);
        await a.up();
        await tester.pumpAndSettle();

        final m = pageTransform(tester).clone();
        final scale = m.storage[0];
        expect(scale, greaterThan(1.3));
        final area = tester.getRect(
          find.byKey(const Key('viewer-picture-area')),
        );
        final at = area.center;
        final top = (area.height - 400) / 2;
        final local =
            (at - area.topLeft - Offset(m.storage[12], m.storage[13])) / scale;
        final finger = await tester.startGesture(at);
        for (final by in const [
          Offset(-60, 0),
          Offset(0, 60),
          Offset(60, 0),
          Offset(0, -55),
        ]) {
          await finger.moveBy(by);
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(pageTransform(tester), m);
        final first = line(tester).first;
        expect(first.dx, closeTo(local.dx / 400, 1e-6));
        expect(first.dy, closeTo((local.dy - top) / 400, 1e-6));
        await finger.up();
        await tester.pump();
        await until(tester, () => undoButton(tester).onPressed != null);
      });

      testWidgets('(bb) what is drawn while computing comes after', (
        tester,
      ) async {
        await openViewer(tester);
        await lift(tester);
        final slow = Completer<ConfidenceMask?>();
        engine.answer = (_) => slow.future;
        await tester.tapAt(on(tester, 0.4, 0.8));
        await tester.pump();
        await tester.tap(find.text('Exclude'));
        await tester.pump();
        await draw(tester, corners(tester, 0.1, 0.1, 0.3, 0.3));
        expect(shown(tester).markers, isEmpty);
        slow.complete(engine.half(const [SelectionPoint.include(0.4, 0.8)]));
        await until(tester, () => shown(tester).markers.length == 2);
        expect(shown(tester).markers.map((m) => m.mode), [
          PointMode.include,
          PointMode.exclude,
        ]);
        await until(tester, () => isLifted(tester));
      });
    });

    testWidgets('(k) Close puts the object down; the next press starts over', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      await tester.tap(find.text('Exclude'));
      await tester.pump();
      await tester.tap(inPanel(find.byTooltip('Close')));
      await tester.pump();
      expect(panel, findsNothing);
      expect(layer, findsNothing);
      expect((closed, engine.releases), (0, 1));
      await lift(tester);
      expect(tester.widget<CutoutPanel>(panel).mode, PointMode.include);
    });

    testWidgets('(l) another picture puts it down', (tester) async {
      final images = [picture('a.png'), picture('b.png')];
      await openViewer(tester, images: images);
      await lift(tester);
      await openViewer(tester, images: images, index: 1);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(engine.releases, 1);
    });

    testWidgets('(m) the viewer going away while analysing is harmless', (
      tester,
    ) async {
      final gate = Completer<void>();
      engine.answer = (points) async {
        await gate.future;
        return engine.half(points);
      };
      await openViewer(tester);
      await press(tester, on(tester, 0.25, 0.5));
      await until(tester, () => engine.asked.isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      gate.complete();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(engine.releases, 1);
    });

    testWidgets('(n) with the bars hidden the panel still shows', (
      tester,
    ) async {
      await openViewer(tester);
      await tester.tapAt(on(tester, 0.25, 0.5));
      await tester.pumpAndSettle();
      expect(barsHidden(tester), isTrue);
      final area = tester.getRect(find.byKey(const Key('viewer-picture-area')));
      await press(tester, area.center - const Offset(100, 0));
      await until(tester, () => isLifted(tester));
      expect(tester.getRect(panel).bottom, 856);
      expect(
        tester.getRect(find.byKey(const Key('viewer-picture-area'))),
        area,
      );
      expect(barsHidden(tester), isTrue);
    });

    testWidgets('(o) the panel covers the bars without moving the picture', (
      tester,
    ) async {
      await openViewer(tester);
      final area = tester.getRect(find.byKey(const Key('viewer-picture-area')));
      final bars = tester.getRect(find.byKey(const Key('viewer-bottom-bar')));
      await lift(tester);
      expect(
        tester.getRect(find.byKey(const Key('viewer-picture-area'))),
        area,
      );
      expect(tester.getRect(panel).top, lessThanOrEqualTo(bars.top));
      expect(tester.getRect(panel).bottom, bars.bottom);
    });

    testWidgets('(w) the covered bars are out of reach of keys and readers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openViewer(tester);
      final next = find.semantics.byPredicate((n) => n.tooltip == 'Next image');
      final icon = find.byIcon(Icons.chevron_right);
      expect(next, findsOne);
      expect(Focus.of(tester.element(icon)).canRequestFocus, isTrue);
      await lift(tester);
      expect(next, findsNothing);
      expect(Focus.of(tester.element(icon)).canRequestFocus, isFalse);
      semantics.dispose();
    });
  });

  group('consent', () {
    final notice = find.byType(CutoutConsentDialog);

    setUp(() => engine.consentState = SegmentationConsent.needed);

    Future<void> ask(WidgetTester tester) async {
      await press(tester, on(tester, 0.75, 0.5));
      await tester.pumpAndSettle();
      expect(notice, findsOneWidget);
    }

    Future<void> agree(WidgetTester tester) async {
      await tester.tap(find.text('同意並摳圖'));
      await tester.pump();
    }

    /// The picture on hold, so that a test can see it being let go of.
    Future<ui.Image> held(WidgetTester tester) async {
      final made = <ui.Image>[];
      final old = ui.Image.onCreate;
      ui.Image.onCreate = made.add;
      addTearDown(() => ui.Image.onCreate = old);
      await ask(tester);
      ui.Image.onCreate = old;
      return made.where((image) => !image.debugDisposed).single;
    }

    testWidgets('(aa) asks first, then lifts what was pressed', (tester) async {
      await openViewer(tester);
      await ask(tester);
      expect(panel, findsNothing);
      expect(engine.loads, 0);
      expect(
        Theme.of(tester.element(find.text('使用摳圖？'))).brightness,
        Brightness.dark,
      );
      await agree(tester);
      await until(tester, () => isLifted(tester));
      expect(engine.grants, 1);
      expect(engine.asked, [
        [const SelectionPoint.include(0.75, 0.5)],
      ]);
      await tester.pump(const Duration(seconds: 1));
      expect(notice, findsNothing);
    });

    testWidgets('(am) a withdrawal that was not saved asks again too', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.withdrawalUnsaved;
      await openViewer(tester);
      await ask(tester);
      expect(engine.loads, 0);
    });

    testWidgets('(ab) once given, it is not asked again', (tester) async {
      engine.consentState = SegmentationConsent.given;
      await openViewer(tester);
      await lift(tester);
      expect(notice, findsNothing);
      expect(engine.grants, 0);
    });

    final refusals = <String, Future<void> Function(WidgetTester)>{
      'the button': (t) => t.tap(find.text('不使用')),
      'a tap beside': (t) => t.tapAt(const Offset(5, 5)),
      'Back': (t) => t.binding.handlePopRoute(),
    };
    refusals.forEach((name, refuse) {
      testWidgets('(ac) refused with $name: nothing, and asks again', (
        tester,
      ) async {
        await openViewer(tester);
        final kept = await held(tester);
        await refuse(tester);
        await tester.pumpAndSettle();
        await settle(tester);
        expect(notice, findsNothing);
        expect(panel, findsNothing);
        expect(viewer, findsOneWidget);
        expect((engine.loads, engine.grants), (0, 0));
        expect(kept.debugDisposed, isTrue);
        expect(find.byType(SnackBar), findsNothing);
        await ask(tester);
      });
    });

    testWidgets('(ad) a consent that is not saved starts nothing', (
      tester,
    ) async {
      engine.granting = false;
      await openViewer(tester);
      final kept = await held(tester);
      await agree(tester);
      await tester.pumpAndSettle();
      expect(engine.loads, 0);
      expect(panel, findsNothing);
      expect(kept.debugDisposed, isTrue);
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.backgroundColor, Colors.red);
      expect(find.text('同意沒有存下，所以沒有開始摳圖。請再試一次。'), findsOneWidget);
      await messageGone(tester);
    });

    final leaving = <String, Future<void> Function(WidgetTester)>{
      'the viewer goes away': (t) =>
          t.pumpWidget(const MaterialApp(home: SizedBox())),
      'another picture is shown': (t) => openViewer(t, index: 1),
      'another book is opened': (t) =>
          openViewer(t, images: [picture('c.png', Uint8List.fromList(halves))]),
    };
    leaving.forEach((name, leave) {
      testWidgets('(ae) the notice goes when $name', (tester) async {
        await openViewer(tester);
        final kept = await held(tester);
        await leave(tester);
        await tester.pumpAndSettle();
        expect(notice, findsNothing);
        expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
        expect(kept.debugDisposed, isTrue);
        expect(panel, findsNothing);
        expect((engine.loads, engine.grants), (0, 0));
        expect(tester.takeException(), isNull);
      });

      testWidgets('(ak) nothing is asked when $name before the engine tells', (
        tester,
      ) async {
        final telling = Completer<void>();
        engine.asking = telling.future;
        await openViewer(tester);
        await press(tester, on(tester, 0.75, 0.5));
        await leave(tester);
        telling.complete();
        await settle(tester);
        expect(notice, findsNothing);
        expect((engine.loads, engine.grants), (0, 0));
        expect(tester.takeException(), isNull);
      });

      testWidgets('(af) nothing starts when $name while saving', (
        tester,
      ) async {
        final saving = Completer<bool>();
        engine.granting = saving.future;
        await openViewer(tester);
        final kept = await held(tester);
        await agree(tester);
        expect(engine.grants, 1);
        await leave(tester);
        await tester.pumpAndSettle();
        saving.complete(true);
        await settle(tester);
        expect(engine.loads, 0);
        expect(panel, findsNothing);
        expect(kept.debugDisposed, isTrue);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('(ag) a second press while the answer is out does nothing', (
      tester,
    ) async {
      final saving = Completer<bool>();
      engine.granting = saving.future;
      await openViewer(tester);
      await ask(tester);
      await agree(tester);
      await tester.pumpAndSettle();
      await press(tester, on(tester, 0.25, 0.5));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      saving.complete(true);
      await until(tester, () => isLifted(tester));
      expect(engine.asked, [
        [const SelectionPoint.include(0.75, 0.5)],
      ]);
    });

    testWidgets('(ah) withdrawn from the panel, the object goes at once', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.given;
      await openViewer(tester);
      await lift(tester);
      await tester.tap(find.byTooltip('About cutout'));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(engine.withdrawals, 1);
      expect(panel, findsNothing);
      expect(viewer, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await ask(tester);
    });

    testWidgets('(ai) a withdrawal that failed is told in red', (tester) async {
      engine.consentState = SegmentationConsent.given;
      engine.withdrawal = (saved: false, ended: true);
      await openViewer(tester);
      await lift(tester);
      await tester.tap(find.byTooltip('About cutout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red,
      );
      await messageGone(tester);
    });

    testWidgets('(al) About outlives the viewer, and still withdraws', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.given;
      final viewers = ValueNotifier(true);
      addTearDown(viewers.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: viewers,
            builder: (_, shown, _) => shown
                ? ImageViewerScreen(
                    images: [picture('a.png')],
                    initialIndex: 0,
                    directorySelector: selector,
                    repository: repository,
                    segmentationEngine: engine,
                    onClose: () {},
                  )
                : const SizedBox(),
          ),
        ),
      );
      await settle(tester);
      await press(tester, tester.getCenter(viewer) - const Offset(40, 0));
      await until(tester, () => isLifted(tester));
      await tester.tap(find.byTooltip('About cutout'));
      await tester.pumpAndSettle();
      viewers.value = false;
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(engine.withdrawals, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('(aj) an engine that sends nothing has no About', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.notNeeded;
      await openViewer(tester);
      await lift(tester);
      expect(find.byTooltip('About cutout'), findsNothing);
      expect(engine.grants, 0);
    });
  });

  group('messages', () {
    testWidgets('(p) nothing found: says so each time, keeps what was lifted', (
      tester,
    ) async {
      engine.answer = (_) => null;
      await openViewer(tester);
      await press(tester, on(tester, 0.25, 0.5));
      await until(
        tester,
        () => find.text('No object found here').evaluate().isNotEmpty,
      );
      expect(panel, findsNothing);
      await messageGone(tester);
      expect(find.byType(SnackBar), findsNothing);

      engine.answer = null;
      await lift(tester);
      engine.answer = (_) => null;
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(on(tester, 0.75, 0.25));
        await until(
          tester,
          () => find.textContaining('Could not include').evaluate().isNotEmpty,
        );
        await messageGone(tester);
        expect(find.byType(SnackBar), findsNothing);
      }
      expect(isLifted(tester), isTrue);
    });

    testWidgets('(q) an engine error is shown in red', (tester) async {
      engine.loadError = StateError('broken');
      await openViewer(tester);
      await press(tester, on(tester, 0.25, 0.5));
      await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red,
      );
      expect(find.textContaining('Failed to cut out object: '), findsOneWidget);
      expect(panel, findsNothing);
      await messageGone(tester);
    });

    testWidgets('(r) so is a picture that cannot be read', (tester) async {
      await openViewer(
        tester,
        images: [
          picture('x.png', Uint8List.fromList([1, 2, 3, 4])),
        ],
      );
      await press(tester, on(tester, 0.5, 0.5));
      await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(
        find.text('Failed to cut out object: the picture cannot be read'),
        findsOneWidget,
      );
      expect(engine.loads, 0);
      await messageGone(tester);
    });
  });

  group('Save', () {
    testWidgets('(s) saves the object as a transparent PNG beside others', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('cutout');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/a-cutout.png').createSync();
      selector.result = dir.path;
      await openViewer(tester);
      await lift(tester);
      await tester.tap(inPanel(find.text('Save')));
      await tester.pump();
      expect(enabled(tester, saveButton), isFalse, reason: 'saving');
      await until(tester, () => repository.saved.isNotEmpty);
      final saved = repository.saved.single;
      expect(saved.name, 'a-cutout-2.png');
      expect(saved.mimeType, 'image/png');
      final corner = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(saved.data);
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData())!;
        // The left half was pressed: the top right is not part of it.
        return (data.getUint8(3), data.getUint8((image.width - 1) * 4 + 3));
      });
      expect(corner, (255, 0));
      await until(tester, () => isLifted(tester));
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('a-cutout-2.png'),
        ),
        findsOneWidget,
      );
      await messageGone(tester);
    });

    testWidgets('(t) cancelled or failed, the object stays lifted', (
      tester,
    ) async {
      await openViewer(tester);
      await lift(tester);
      selector.result = null;
      await tester.tap(inPanel(find.text('Save')));
      await tester.pump();
      await until(tester, () => isLifted(tester));
      expect(find.byType(SnackBar), findsNothing);

      selector.result = '/out';
      repository.error = const FileSystemException('disk full');
      await tester.tap(inPanel(find.text('Save')));
      await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(find.text('Failed to save image: disk full'), findsOneWidget);
      await messageGone(tester);
      expect(isLifted(tester), isTrue);
    });
  });

  // The full-screen viewer over the page, and the split view's pane.
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    group('in the app at $size', () {
      Future<void> openApp(WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final images = [picture('a.png'), picture('b.png')];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              epubProvider.overrideWith(() => _Book(images)),
              segmentationEngineProvider.overrideWithValue(engine),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await settle(tester);
        await tester.tap(
          find
              .descendant(
                of: find.byType(ImageGrid),
                matching: find.byType(Image),
              )
              .first,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        await settle(tester);
      }

      Offset centre(WidgetTester tester) =>
          tester.getCenter(find.byKey(const Key('viewer-picture-area')));

      testWidgets('(u) Back puts the object down, then closes the viewer', (
        tester,
      ) async {
        await openApp(tester);
        await press(tester, centre(tester) - const Offset(50, 0));
        await until(tester, () => isLifted(tester));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(viewer, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(viewer, findsNothing);
      });

      testWidgets('(v) a message can be seen and tapped', (tester) async {
        engine.answer = (_) => null;
        await openApp(tester);
        await press(tester, centre(tester) - const Offset(50, 0));
        final message = find.byType(SnackBar);
        await until(tester, () => message.evaluate().isNotEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(message.hitTestable(), findsOneWidget);
        expect(find.descendant(of: viewer, matching: message), findsOneWidget);
        await messageGone(tester);
      });
    });
  }
}

/// Never says whether it is supported.
class _SilentEngine extends FakeSegmentationEngine {
  @override
  Future<bool> isSupported() => Completer<bool>().future;
}
