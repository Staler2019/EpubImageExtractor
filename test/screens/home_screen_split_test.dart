import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/utils/hero_rect.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

import '../helpers/png_fixture.dart';

class _StubbedEpubNotifier extends EpubNotifier {
  _StubbedEpubNotifier(this._seed);
  final EpubState _seed;

  @override
  EpubState build() => _seed;
}

bool _onScreen(WidgetTester tester, Finder f) {
  if (f.evaluate().isEmpty) return false;
  final r = tester.getRect(f.first);
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  return r.right > 0 &&
      r.left < size.width &&
      r.bottom > 0 &&
      r.top < size.height;
}

const _landscape = Size(1280, 800);
const _portrait = Size(800, 1280);

final _pane = find.byKey(const Key('split-pane'));
final _strip = find.byKey(const Key('viewer-thumb-0'));

double _titleHeight(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('split-title-collapse'))).height;

double _galleryLeft(WidgetTester tester) =>
    tester.getTopLeft(find.byKey(const Key('split-gallery'))).dx;

double _layerOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find
          .ancestor(
            of: find.byType(ImageViewerScreen),
            matching: find.byType(FadeTransition),
          )
          .first,
    )
    .opacity
    .value;

void main() {
  final book = BookModel(
    title: 'Test Book',
    author: 'Test Author',
    filePath: '/path/to/test.epub',
  );
  final images = [
    for (var i = 1; i <= 6; i++)
      BookImage(
        id: 'image$i',
        name: 'test_image$i.jpg',
        mimeType: 'image/jpeg',
        data: Uint8List.fromList([1, 2, 3, 4]),
      ),
  ];

  Future<void> pumpHome(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seed = EpubState(
      selectedBook: book,
      extraction: ExtractionResult.success(images: images),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epubProvider.overrideWith(() => _StubbedEpubNotifier(seed)),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
  }

  void rotate(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
  }

  testWidgets('(a) landscape: tapping a cell opens the split view and Close '
      'restores', (tester) async {
    await pumpHome(tester, _landscape);

    double headerHeight() =>
        tester.getSize(find.byKey(const Key('split-header-collapse'))).height;

    expect(find.text('6 images found'), findsOneWidget);
    expect(find.text('Extract Images'), findsOneWidget);
    expect(headerHeight(), greaterThan(0));

    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(_pane, findsOneWidget);
    expect(_onScreen(tester, find.text('Extract Images')), isFalse);
    expect(_onScreen(tester, find.text('Test Book')), isFalse);
    expect(_onScreen(tester, find.text('EPUB Image Extractor')), isFalse);
    expect(headerHeight(), 0);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(_onScreen(tester, find.text('Extract Images')), isTrue);
    expect(_onScreen(tester, find.text('Test Book')), isTrue);
    expect(_onScreen(tester, find.text('EPUB Image Extractor')), isTrue);
    expect(headerHeight(), greaterThan(0));
  });

  testWidgets('(b) portrait: a tap opens the full-screen layer with the strip '
      'over the sidebar', (tester) async {
    await pumpHome(tester, _portrait);
    await tester.tap(find.bySemanticsLabel('Open image 2'));
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(_pane, findsNothing);
    expect(_strip, findsOneWidget);
    expect(find.text('Image 2 of 6'), findsOneWidget);
    expect(find.byTooltip('Collapse gallery'), findsNothing);
    expect(find.text('Extract Images').hitTestable(), findsNothing);
    expect(find.text('EPUB Image Extractor').hitTestable(), findsNothing);
    expect(tester.getSize(find.byType(ImageViewerScreen)), _portrait);
  });

  testWidgets('(c) rotating keeps the picture and switches at once', (
    tester,
  ) async {
    await pumpHome(tester, _landscape);
    await tester.tap(find.bySemanticsLabel('Open image 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(find.text('Image 4 of 6'), findsOneWidget);

    rotate(tester, _portrait);
    await tester.pump();
    expect(_pane, findsNothing);
    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(find.text('Image 4 of 6'), findsOneWidget);
    expect(_strip, findsOneWidget);
    expect(_layerOpacity(tester), 1);

    rotate(tester, _landscape);
    await tester.pump();
    expect(_pane, findsOneWidget);
    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(find.text('Image 4 of 6'), findsOneWidget);
    expect(_titleHeight(tester), 0);
    expect(_galleryLeft(tester), 0);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('(d) closing first, then rotating shows nothing', (tester) async {
    await pumpHome(tester, _portrait);
    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);

    rotate(tester, _landscape);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(_titleHeight(tester), greaterThan(0));

    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    rotate(tester, _portrait);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);
  });

  testWidgets('(e) system back closes the layer', (tester) async {
    await pumpHome(tester, _portrait);
    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(find.text('Extract Images').hitTestable(), findsOneWidget);
  });

  testWidgets('(f) a cell tapped during the layer close is ignored', (
    tester,
  ) async {
    await pumpHome(tester, _portrait);
    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ImageViewerScreen), findsOneWidget);
    await tester.tap(
      find.bySemanticsLabel('Open image 4'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);

    rotate(tester, _landscape);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(_titleHeight(tester), greaterThan(0));
  });

  testWidgets('(g) portrait: the picture flies from the split view gallery '
      'into the full-screen layer and back', (tester) async {
    final png = await makePng(tester, 300, 400);
    final pngs = [
      for (var i = 1; i <= 6; i++)
        BookImage(
          id: 'image$i',
          name: 'test_image$i.png',
          mimeType: 'image/png',
          data: Uint8List.fromList(png),
        ),
    ];
    tester.view.physicalSize = _portrait;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seed = EpubState(
      selectedBook: book,
      extraction: ExtractionResult.success(images: pngs),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epubProvider.overrideWith(() => _StubbedEpubNotifier(seed)),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    final grid = tester.widget<ImageGrid>(find.byType(ImageGrid));
    await precacheThumbnails(tester, tester.element(find.byType(ImageGrid)), [
      for (final image in pngs)
        ResizeImage.resizeIfNeeded(
          grid.cacheImageWidth,
          null,
          MemoryImage(image.data),
        ),
    ]);

    final flight = find.byKey(const Key('hero-flight'));
    final area = find.byKey(const Key('viewer-picture-area'));

    /// The flight's drawImageRect destination in global coordinates.
    Rect? paintedDst() {
      Rect? dst;
      expect(
        flight,
        paints..everything((method, args) {
          if (method == #drawImageRect && dst == null) dst = args[2] as Rect;
          return true;
        }),
      );
      return dst?.shift(tester.getTopLeft(flight));
    }

    void expectBetween(Rect dst, Rect a, Rect b) {
      bool within(double v, double x, double y) =>
          v > (x < y ? x : y) - 0.5 && v < (x < y ? y : x) + 0.5;
      expect(within(dst.left, a.left, b.left), isTrue);
      expect(within(dst.top, a.top, b.top), isTrue);
      expect(within(dst.right, a.right, b.right), isTrue);
      expect(within(dst.bottom, a.bottom, b.bottom), isTrue);
      expect(dst.width, greaterThan(a.width));
      expect(dst.width, lessThan(b.width));
    }

    final cell = find.bySemanticsLabel('Open image 2');
    final from = tester.getRect(cell);
    await tester.tap(cell);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pane, findsNothing);
    final fitted = containFitRect(const Size(300, 400), tester.getRect(area));
    expectBetween(paintedDst()!, from, fitted);
    await tester.pumpAndSettle();
    expect(flight, findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expectBetween(paintedDst()!, tester.getRect(cell), fitted);
    await tester.pumpAndSettle();
    expect(flight, findsNothing);
  });

  group('zoom levels', () {
    final many = [
      for (var i = 1; i <= 30; i++)
        BookImage(
          id: 'image$i',
          name: 'test_image$i.jpg',
          mimeType: 'image/jpeg',
          data: Uint8List.fromList([1, 2, 3, 4]),
        ),
    ];

    Future<void> pumpZoomHome(
      WidgetTester tester,
      Size size, {
      int? storedLevel,
    }) async {
      SharedPreferences.setMockInitialValues({
        if (storedLevel != null) 'gallery_zoom_level': storedLevel,
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final seed = EpubState(
        selectedBook: book,
        extraction: ExtractionResult.success(images: many),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(() => _StubbedEpubNotifier(seed)),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      // The stored level loads in a microtask, then the screen rebuilds.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('(a) stored level 1 on a phone → 4 per row', (tester) async {
      await pumpZoomHome(tester, const Size(390, 844), storedLevel: 1);
      expect(_perRow(tester), 4);
    });

    testWidgets('(b) stored level 1 on a landscape tablet → 7 per row closed, '
        '4 per row in the split gallery', (tester) async {
      await pumpZoomHome(tester, _landscape, storedLevel: 1);
      expect(_perRow(tester), 7);
      await tester.tap(find.bySemanticsLabel('Open image 1'));
      await tester.pumpAndSettle();
      expect(_pane, findsOneWidget);
      expect(_perRow(tester), 4);
    });

    testWidgets('(c) a pinch on the split gallery changes the shared level', (
      tester,
    ) async {
      await pumpZoomHome(tester, _landscape, storedLevel: 0);
      await tester.tap(find.bySemanticsLabel('Open image 1'));
      await tester.pumpAndSettle();
      expect(_pane, findsOneWidget);
      final gallery = tester.getRect(find.byType(GridView));
      final center = Offset(gallery.center.dx, gallery.top + 300);
      final g1 = await tester.startGesture(
        center - const Offset(50, 0),
        pointer: 1,
      );
      final g2 = await tester.startGesture(
        center + const Offset(50, 0),
        pointer: 2,
      );
      await tester.pump();
      await g1.moveTo(center - const Offset(30, 0));
      await g2.moveTo(center + const Offset(30, 0));
      await tester.pump();
      await g2.up();
      await g1.up();
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('gallery_zoom_level'), 1);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // The close reports dismissed only once its time is past the 200 ms
      // (animation_controller.dart: isDone is `t > duration`), one more
      // millisecond.
      await tester.pump(const Duration(milliseconds: 1));
      expect(_perRow(tester), 7);
    });
  });
}

/// The number of gallery cells in the first row, from the drawn rects.
int _perRow(WidgetTester tester) {
  Finder cell(int n) => find.bySemanticsLabel('Open image $n');
  final top = tester.getRect(cell(1)).top;
  var n = 1;
  while (cell(n + 1).evaluate().isNotEmpty &&
      (tester.getRect(cell(n + 1)).top - top).abs() < 0.5) {
    n++;
  }
  return n;
}
