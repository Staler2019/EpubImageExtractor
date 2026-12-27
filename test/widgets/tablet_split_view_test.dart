import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/utils/gallery_zoom.dart';
import 'package:epud_image_extractor/utils/hero_rect.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';
import 'package:epud_image_extractor/widgets/tablet_split_view.dart';

import '../helpers/png_fixture.dart';

List<BookImage> _makeImages() => [
  for (var i = 1; i <= 3; i++)
    BookImage(
      id: 'image$i',
      name: 'test_image$i.jpg',
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3, 4]),
    ),
];

final _images = _makeImages();

/// Keeps the shown index the way the home screen does, wired to the split
/// view's callbacks; a new images list clears it.
class _SplitHost extends StatefulWidget {
  const _SplitHost({
    super.key,
    required this.images,
    required this.splitEnabled,
    required this.initialShown,
    required this.sidebarWidth,
    required this.closedColumns,
  });

  final List<BookImage> images;
  final bool splitEnabled;
  final int? initialShown;
  final double sidebarWidth;
  final int closedColumns;

  @override
  State<_SplitHost> createState() => _SplitHostState();
}

class _SplitHostState extends State<_SplitHost> {
  late int? shown = widget.initialShown;

  void show(int? i) => setState(() => shown = i);

  @override
  void didUpdateWidget(_SplitHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.images, oldWidget.images)) shown = null;
  }

  @override
  Widget build(BuildContext context) {
    return TabletSplitView(
      title: 'Split title',
      sidebar: const Text('SIDEBAR'),
      sidebarWidth: widget.sidebarWidth,
      images: widget.images,
      emptyState: const Text('EMPTY'),
      closedColumns: widget.closedColumns,
      cacheImageWidth: 100,
      shownIndex: shown,
      splitEnabled: widget.splitEnabled,
      onShow: (i) => setState(() => shown = i),
      onClose: () => setState(() => shown = null),
    );
  }
}

final _hostKey = GlobalKey<_SplitHostState>();

_SplitHostState get _host => _hostKey.currentState!;

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  List<BookImage>? images,
  bool disableAnimations = false,
  double sidebarWidth = 300,
  int closedColumns = 4,
  bool splitEnabled = true,
  int? shownIndex,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: _SplitHost(
          key: _hostKey,
          images: images ?? _images,
          splitEnabled: splitEnabled,
          initialShown: shownIndex,
          sidebarWidth: sidebarWidth,
          closedColumns: closedColumns,
        ),
      ),
    ),
  );
}

Finder _cell(int n) => find.bySemanticsLabel('Open image $n');

Finder _ring(WidgetTester tester, int n) {
  final primary = Theme.of(
    tester.element(find.byType(GridView)),
  ).colorScheme.primary;
  return find.descendant(
    of: _cell(n),
    matching: find.byWidgetPredicate((w) {
      if (w is! Container) return false;
      final d = w.foregroundDecoration;
      if (d is! BoxDecoration) return false;
      final b = d.border;
      return b is Border && b.top.width == 3 && b.top.color == primary;
    }),
  );
}

int _columns(WidgetTester tester) {
  final grid = tester.widget<GridView>(find.byType(GridView));
  return (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
      .crossAxisCount;
}

double _paneLeft(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ImageViewerScreen)).dx;

double _titleHeight(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('split-title-collapse'))).height;

Future<void> _dragDown(WidgetTester tester, double dy) async {
  final g = await tester.startGesture(const Offset(600, 300));
  for (var i = 0; i < 10; i++) {
    await g.moveBy(Offset(0, dy / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  await g.up();
  await tester.pumpAndSettle();
}

List<BookImage> _manyImages(int n) => [
  for (var i = 1; i <= n; i++)
    BookImage(
      id: 'image$i',
      name: 'test_image$i.jpg',
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3, 4]),
    ),
];

final _handle = find.byKey(const Key('split-collapse-handle'));

double _galleryLeft(WidgetTester tester) =>
    tester.getTopLeft(find.byKey(const Key('split-gallery'))).dx;

double _handleLeft(WidgetTester tester) => tester.getTopLeft(_handle).dx;

double _chevronAngle(WidgetTester tester) {
  final t = tester.widget<Transform>(
    find
        .ancestor(
          of: find.descendant(
            of: _handle,
            matching: find.byIcon(Icons.chevron_left),
          ),
          matching: find.byType(Transform),
        )
        .first,
  );
  final m = t.transform.storage;
  return math.atan2(m[1], m[0]);
}

Future<void> _tapHandle(WidgetTester tester) async {
  await tester.tap(_handle);
  await tester.pump();
}

Future<void> _openCollapsed(
  WidgetTester tester, {
  int cell = 1,
  List<BookImage>? images,
}) async {
  await _pump(tester, images: images);
  await tester.tap(_cell(cell));
  await tester.pumpAndSettle();
  await _tapHandle(tester);
  await tester.pumpAndSettle();
}

void _expectClosed(WidgetTester tester) {
  expect(find.byType(ImageViewerScreen), findsNothing);
  expect(_handle, findsNothing);
  expect(_titleHeight(tester), greaterThan(0));
  expect(tester.getSize(find.byKey(const Key('split-sidebar'))).width, 301);
}

Future<void> _expectOpensExpanded(WidgetTester tester) async {
  await tester.tap(_cell(1));
  await tester.pumpAndSettle();
  expect(_galleryLeft(tester), 0);
  expect(_handleLeft(tester), 396);
}

void main() {
  for (final size in [const Size(1280, 800), const Size(1100, 800)]) {
    final sidebar = size.width == 1280 ? 300.0 : 280.0;
    group('TabletSplitView at ${size.width}x${size.height}', () {
      testWidgets('closed: title, sidebar and four columns, no viewer', (
        tester,
      ) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        expect(find.text('Split title'), findsOneWidget);
        expect(find.text('SIDEBAR'), findsOneWidget);
        expect(tester.getTopLeft(find.text('SIDEBAR')).dx, 0);
        expect(_columns(tester), 4);
        expect(find.byType(ImageViewerScreen), findsNothing);
        expect(
          _titleHeight(tester),
          tester.getSize(find.byType(AppBar)).height,
        );
        expect(_titleHeight(tester), greaterThan(0));
        expect(
          tester.getSize(find.byType(ImageGrid)).width,
          size.width - sidebar - 1,
        );
      });

      testWidgets('tapping a cell opens the split view', (tester) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        await tester.tap(_cell(2));
        await tester.pumpAndSettle();

        expect(find.byType(ImageViewerScreen), findsOneWidget);
        expect(_paneLeft(tester), 421);
        expect(tester.getSize(find.byType(ImageGrid)).width, 420);
        expect(_columns(tester), 3);
        expect(tester.getSize(_cell(1)).width, closeTo((420 - 4) / 3, 0.01));
        expect(
          tester.getTopRight(find.text('SIDEBAR')).dx,
          lessThanOrEqualTo(0),
        );
        expect(_titleHeight(tester), 0);
        expect(find.text('Image 2 of 3'), findsOneWidget);
        expect(find.byKey(const Key('viewer-thumb-0')), findsNothing);
        expect(_ring(tester, 2), findsOneWidget);
        expect(_ring(tester, 1), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('mid animation the pane is between its two ends', (
        tester,
      ) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        await tester.tap(_cell(1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final left = _paneLeft(tester);
        expect(left, greaterThan(421));
        expect(left, lessThan(size.width + 1));
        await tester.pumpAndSettle();
      });

      testWidgets('Close brings the layout back', (tester) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        await tester.tap(_cell(1));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(ImageViewerScreen), findsNothing);
        expect(tester.getTopLeft(find.text('SIDEBAR')).dx, 0);
        expect(
          _titleHeight(tester),
          tester.getSize(find.byType(AppBar)).height,
        );
        expect(_columns(tester), 4);
      });

      testWidgets('system back closes the same way', (tester) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        await tester.tap(_cell(1));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(ImageViewerScreen), findsNothing);
        expect(find.text('Split title'), findsOneWidget);
        expect(_columns(tester), 4);
      });

      testWidgets('drag-down in the pane closes it', (tester) async {
        await _pump(tester, size: size, sidebarWidth: sidebar);
        await tester.tap(_cell(1));
        await tester.pumpAndSettle();
        await _dragDown(tester, 200);
        expect(find.byType(ImageViewerScreen), findsNothing);
        expect(_columns(tester), 4);
      });
    });
  }

  group('TabletSplitView while open', () {
    testWidgets('tapping another cell shows that picture', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(_cell(3));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
      expect(_ring(tester, 3), findsOneWidget);
      expect(_ring(tester, 1), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping the original cell after Next still reaches it', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Next in the pane moves the ring', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(_ring(tester, 2), findsOneWidget);
      expect(_ring(tester, 1), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new images list closes the split at once', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await _pump(tester, images: _makeImages());
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(find.text('Split title'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('back at 200 ms of the open reverses from there', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.binding.handlePopRoute();
      final lefts = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.byType(ImageViewerScreen).evaluate().isNotEmpty) {
          lefts.add(_paneLeft(tester));
        }
      }
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(lefts, isNotEmpty);
      expect(lefts.contains(421), isFalse);
    });

    testWidgets('a cell tapped during the close is ignored', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(_cell(3), warnIfMissed: false);
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      expect(_ring(tester, 1), findsOneWidget);
      expect(_ring(tester, 3), findsNothing);
      await tester.pump();
      expect(find.text('Image 1 of 3'), findsOneWidget);
      expect(find.text('Image 3 of 3'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('closing then tapping again opens at the tapped cell', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(_cell(3));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
    });
  });

  group('TabletSplitView gallery does not jump', () {
    testWidgets('the tapped cell keeps its distance on every frame', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 30; i++)
          BookImage(
            id: 'image$i',
            name: 'test_image$i.jpg',
            mimeType: 'image/jpeg',
            data: Uint8List.fromList([1, 2, 3, 4]),
          ),
      ];
      await _pump(tester, images: many, closedColumns: 5);
      final cell = (1280 - 300 - 1 - 8) / 5;
      tester
          .widget<GridView>(find.byType(GridView))
          .controller!
          .jumpTo(2 * (cell + 2) - 150);
      await tester.pump();
      double offset() =>
          tester.getTopLeft(_cell(12)).dy -
          tester.getTopLeft(find.byType(GridView)).dy;
      expect(offset(), closeTo(150, 2));

      final seen = <double>[];
      await tester.tap(_cell(12));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_cell(12).evaluate().isNotEmpty) seen.add(offset());
      }
      await tester.pumpAndSettle();
      seen.add(offset());
      await tester.tap(find.byTooltip('Close'));
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_cell(12).evaluate().isNotEmpty) seen.add(offset());
      }
      await tester.pumpAndSettle();
      seen.add(offset());
      expect(seen.length, greaterThan(40));
      for (final o in seen) {
        expect(o, closeTo(150, 2));
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('TabletSplitView animation timing', () {
    testWidgets('with animations disabled everything switches at once', (
      tester,
    ) async {
      await _pump(tester, disableAnimations: true);
      await tester.tap(_cell(1));
      await tester.pump();
      expect(_paneLeft(tester), 421);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('the close takes 200 ms', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      // The controller finishes strictly after its duration, so one more
      // millisecond is needed to reach the dismissed status.
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('the open takes 400 ms', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_paneLeft(tester), greaterThan(421));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(_paneLeft(tester), 421);
    });
  });

  group('TabletSplitView collapse', () {
    testWidgets('open: the handle sits on the divider', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse gallery'), findsOneWidget);
      expect(find.byTooltip('Expand gallery'), findsNothing);
      final button = find.descendant(
        of: _handle,
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(button), const Size(48, 48));
      expect(_handleLeft(tester), 396);
      final gallery = tester.getRect(find.byKey(const Key('split-gallery')));
      expect(tester.getCenter(button).dy, closeTo(gallery.center.dy, 0.01));
      expect(_chevronAngle(tester), 0);
    });

    testWidgets('tapping the handle collapses in 300 ms', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await _tapHandle(tester);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        _paneLeft(tester),
        closeTo(421 * (1 - Easing.standard.transform(0.5)), 1),
      );
      await tester.pump(const Duration(milliseconds: 149));
      expect(_paneLeft(tester), greaterThan(0));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(_galleryLeft(tester), -421);
      expect(_paneLeft(tester), 0);
      expect(tester.getSize(find.byType(ImageViewerScreen)).width, 1280);
      expect(_handleLeft(tester), 0);
      expect(find.byTooltip('Expand gallery'), findsOneWidget);
      expect(find.byTooltip('Collapse gallery'), findsNothing);
      expect(_chevronAngle(tester), closeTo(math.pi, 1e-6));
    });

    testWidgets('tapping again expands', (tester) async {
      await _openCollapsed(tester);
      await _tapHandle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(_galleryLeft(tester), 0);
      expect(_paneLeft(tester), 421);
      expect(_handleLeft(tester), 396);
      expect(_chevronAngle(tester), closeTo(0, 1e-6));
      expect(find.byTooltip('Collapse gallery'), findsOneWidget);
    });

    testWidgets('the ring follows the picture while collapsed', (tester) async {
      await _openCollapsed(tester, cell: 12, images: _manyImages(30));
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byTooltip('Next image'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Image 22 of 30'), findsOneWidget);
      await _tapHandle(tester);
      await tester.pumpAndSettle();
      expect(_ring(tester, 22), findsOneWidget);
      final gallery = tester.getRect(find.byKey(const Key('split-gallery')));
      final cell = tester.getRect(_cell(22));
      final roomy = gallery.inflate(0.01);
      expect(roomy.contains(cell.topLeft), isTrue);
      expect(roomy.contains(cell.bottomRight), isTrue);
    });

    testWidgets('Close while collapsed closes and the next open expands', (
      tester,
    ) async {
      await _openCollapsed(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      _expectClosed(tester);
      await _expectOpensExpanded(tester);
    });

    testWidgets('system back while collapsed closes too', (tester) async {
      await _openCollapsed(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      _expectClosed(tester);
      await _expectOpensExpanded(tester);
    });

    testWidgets('a new images list resets the collapse', (tester) async {
      await _openCollapsed(tester);
      await _pump(tester, images: _makeImages());
      await tester.pump();
      _expectClosed(tester);
      await _expectOpensExpanded(tester);
    });

    testWidgets('with animations disabled the collapse is immediate', (
      tester,
    ) async {
      await _pump(tester, disableAnimations: true);
      await tester.tap(_cell(1));
      await tester.pump();
      await _tapHandle(tester);
      await tester.pump();
      expect(_galleryLeft(tester), -421);
      expect(_paneLeft(tester), 0);
      expect(_handleLeft(tester), 0);
    });
  });

  group('TabletSplitView shared state', () {
    testWidgets('(a) split disabled: a tap reports the cell, no pane', (
      tester,
    ) async {
      await _pump(tester, splitEnabled: false);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      expect(_host.shown, 1);
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(_handle, findsNothing);
      expect(_ring(tester, 2), findsNothing);
      expect(_titleHeight(tester), greaterThan(0));
    });

    testWidgets('(b) disabling while open closes on the next frame', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(3));
      await tester.pumpAndSettle();
      await _pump(tester, splitEnabled: false);
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(_handle, findsNothing);
      expect(_titleHeight(tester), tester.getSize(find.byType(AppBar)).height);
      expect(_host.shown, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('(c) re-enabling with a shown index opens fully in one frame', (
      tester,
    ) async {
      await _openCollapsed(tester, cell: 3);
      await _pump(tester, splitEnabled: false);
      expect(_host.shown, 2);
      await _pump(tester);
      expect(_paneLeft(tester), 421);
      expect(_titleHeight(tester), 0);
      expect(_galleryLeft(tester), 0);
      expect(_ring(tester, 3), findsOneWidget);
      expect(find.text('Image 3 of 3'), findsOneWidget);
      expect(find.byTooltip('Collapse gallery'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('(d) mounted with a shown index is open on the first frame', (
      tester,
    ) async {
      await _pump(tester, shownIndex: 2);
      expect(_paneLeft(tester), 421);
      expect(_titleHeight(tester), 0);
      expect(find.text('Image 3 of 3'), findsOneWidget);
      expect(_ring(tester, 3), findsOneWidget);
    });

    testWidgets('(e) Close reports at once and the pane leaves in 200 ms', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      expect(_host.shown, 0);
      await tester.tap(find.byTooltip('Close'));
      expect(_host.shown, isNull);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 101));
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('(f) the host clearing the index closes at once', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      _host.show(null);
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(_titleHeight(tester), greaterThan(0));
    });

    testWidgets('(g) a cell tapped during the close is not reported', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(_cell(3), warnIfMissed: false);
      await tester.pump();
      expect(_host.shown, isNull);
      await tester.pumpAndSettle();
      expect(_host.shown, isNull);
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('Next in the pane reports the new index', (tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(_host.shown, 1);
    });
  });

  testWidgets('without images the empty state shows and nothing opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TabletSplitView(
            title: 'Split title',
            sidebar: Text('SIDEBAR'),
            sidebarWidth: 300,
            images: null,
            emptyState: Text('EMPTY'),
            closedColumns: 4,
            cacheImageWidth: 100,
            onShow: _ignoreShow,
            onClose: _ignoreClose,
          ),
        ),
      ),
    );
    expect(find.text('EMPTY'), findsOneWidget);
    expect(find.byType(ImageGrid), findsNothing);
  });

  group('chrome toggle', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    double handleOpacity(WidgetTester tester) => tester
        .widget<FadeTransition>(
          find.descendant(of: _handle, matching: find.byType(FadeTransition)),
        )
        .opacity
        .value;

    Future<void> tapPane(WidgetTester tester) async {
      await tester.tapAt(tester.getCenter(find.byType(PageView)));
      await tester.pumpAndSettle();
    }

    Future<void> open1(WidgetTester tester) async {
      await _pump(tester);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
    }

    testWidgets('(a) a tap on the pane picture hides the handle', (
      tester,
    ) async {
      await open1(tester);
      expect(handleOpacity(tester), 1);
      await tapPane(tester);
      expect(handleOpacity(tester), 0);
      await tester.tap(find.byTooltip('Collapse gallery'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse gallery'), findsOneWidget);
      expect(_galleryLeft(tester), 0);
    });

    testWidgets('(b) a second tap shows the handle again', (tester) async {
      await open1(tester);
      await tapPane(tester);
      await tapPane(tester);
      expect(handleOpacity(tester), 1);
      await tester.tap(find.byTooltip('Collapse gallery'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand gallery'), findsOneWidget);
    });

    testWidgets('(c) collapsed, a tap hides the expand handle', (tester) async {
      await open1(tester);
      await tester.tap(find.byTooltip('Collapse gallery'));
      await tester.pumpAndSettle();
      await tapPane(tester);
      expect(handleOpacity(tester), 0);
      await tester.tap(find.byTooltip('Expand gallery'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand gallery'), findsOneWidget);
      expect(_galleryLeft(tester), -421);
    });

    testWidgets('(d) drag-down closes while hidden; reopening shows it', (
      tester,
    ) async {
      await open1(tester);
      await tapPane(tester);
      await _dragDown(tester, 150);
      expect(find.byType(ImageViewerScreen), findsNothing);
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      expect(handleOpacity(tester), 1);
      expect(find.byTooltip('Close'), findsOneWidget);
    });

    testWidgets('(e) the host clearing the index resets the handle', (
      tester,
    ) async {
      await open1(tester);
      await tapPane(tester);
      _host.show(null);
      await tester.pumpAndSettle();
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
      expect(handleOpacity(tester), 1);
    });
  });

  group('flight', () {
    const picture = Size(300, 400);
    final flight = find.byKey(const Key('hero-flight'));
    final paneArea = find.descendant(
      of: find.byKey(const Key('split-pane')),
      matching: find.byKey(const Key('viewer-picture-area')),
    );

    Future<List<BookImage>> pumpFlightSplit(
      WidgetTester tester, {
      bool disableAnimations = false,
    }) async {
      final png = await makePng(tester, 300, 400);
      final pngs = [
        for (var i = 1; i <= 3; i++)
          BookImage(
            id: 'image$i',
            name: 'test_image$i.png',
            mimeType: 'image/png',
            data: Uint8List.fromList(png),
          ),
      ];
      await _pumpFlightHost(
        tester,
        images: pngs,
        disableAnimations: disableAnimations,
      );
      await precacheThumbnails(tester, tester.element(find.byType(GridView)), [
        for (final image in pngs)
          ResizeImage.resizeIfNeeded(300, null, MemoryImage(image.data)),
      ]);
      return pngs;
    }

    /// The flight's drawImageRect destination in global coordinates, or
    /// null when it drew no picture.
    Rect? paintedDst(WidgetTester tester) {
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

    Rect fitted(WidgetTester tester) =>
        containFitRect(picture, tester.getRect(paneArea));

    void expectRect(Rect? actual, Rect expected) {
      expect(actual, isNotNull);
      expect(actual!.left, closeTo(expected.left, 0.5));
      expect(actual.top, closeTo(expected.top, 0.5));
      expect(actual.right, closeTo(expected.right, 0.5));
      expect(actual.bottom, closeTo(expected.bottom, 0.5));
    }

    /// Where [dst] lies between [from] (0) and [to] (1); fails unless [dst]
    /// is that lerp.
    double progressBetween(Rect dst, Rect from, Rect to) {
      final p = (dst.width - from.width) / (to.width - from.width);
      expectRect(dst, Rect.lerp(from, to, p)!);
      return p;
    }

    testWidgets('(a) opening flies the thumbnail into the moving pane', (
      tester,
    ) async {
      await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pump();
      final lefts = <double>[];
      for (final ms in [100, 200]) {
        await tester.pump(const Duration(milliseconds: 100));
        final cell = tester.getRect(_cell(2));
        final p = Easing.emphasizedDecelerate.transform(ms / 400);
        expectRect(paintedDst(tester), Rect.lerp(cell, fitted(tester), p)!);
        lefts.add(tester.getRect(paneArea).left);
      }
      expect(lefts[1], lessThan(lefts[0]));
      await tester.pumpAndSettle();
    });

    testWidgets('(b) once settled there is no flight', (tester) async {
      await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
    });

    testWidgets('(c) Close flies back towards the current cell', (
      tester,
    ) async {
      await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final p1 = progressBetween(
        paintedDst(tester)!,
        tester.getRect(_cell(3)),
        fitted(tester),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final p2 = progressBetween(
        paintedDst(tester)!,
        tester.getRect(_cell(3)),
        fitted(tester),
      );
      expect(p1, lessThan(1));
      expect(p2, greaterThan(0));
      expect(p2, lessThan(p1));
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
    });

    testWidgets('(d) Close with the gallery collapsed still flies', (
      tester,
    ) async {
      await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pumpAndSettle();
      await _tapHandle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(paintedDst(tester), isNotNull);
      await tester.pumpAndSettle();
    });

    testWidgets('(e) back during the open reverses the flight from there', (
      tester,
    ) async {
      await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final before = paintedDst(tester)!.width - tester.getRect(_cell(2)).width;
      await tester.binding.handlePopRoute();
      // The reverse starts on this frame, from where the open was.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final after = paintedDst(tester)!.width - tester.getRect(_cell(2)).width;
      expect(after, greaterThan(0));
      expect(after, lessThan(before));
      await tester.pumpAndSettle();
    });

    testWidgets('(f) with animations disabled there is no flight', (
      tester,
    ) async {
      await pumpFlightSplit(tester, disableAnimations: true);
      await tester.tap(_cell(2));
      await tester.pump();
      expect(flight, findsNothing);
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(flight, findsNothing);
    });

    testWidgets('(g) turning to portrait mid-flight ends the flight', (
      tester,
    ) async {
      final pngs = await pumpFlightSplit(tester);
      await tester.tap(_cell(2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(paintedDst(tester), isNotNull);
      await _pumpFlightHost(tester, images: pngs, splitEnabled: false);
      expect(flight, findsNothing);
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
    });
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

    Future<void> pumpZoom(
      WidgetTester tester, {
      required int closedColumns,
      required int openColumns,
      List<int> closedColumnLevels = const [],
      ValueChanged<int>? onLevelChanged,
    }) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: _ZoomSplitHost(
              images: many,
              closedColumns: closedColumns,
              openColumns: openColumns,
              closedColumnLevels: closedColumnLevels,
              onLevelChanged: onLevelChanged,
            ),
          ),
        ),
      );
    }

    testWidgets('(a) closed and open column counts come from the parent', (
      tester,
    ) async {
      await pumpZoom(tester, closedColumns: 7, openColumns: 4);
      expect(_perRow(tester), 7);
      await tester.tap(_cell(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_perRow(tester), 4);
      await tester.pumpAndSettle();
      expect(_perRow(tester), 4);
    });

    testWidgets('(b) the open gallery pinches with the phone levels', (
      tester,
    ) async {
      final changes = <int>[];
      await pumpZoom(
        tester,
        closedColumns: 5,
        openColumns: 3,
        closedColumnLevels: const [5, 7, 12],
        onLevelChanged: changes.add,
      );
      await tester.tap(_cell(1));
      await tester.pumpAndSettle();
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
      expect(changes, [snapZoomLevel(phoneColumnLevels, 3, 0.6)]);
      expect(changes, [1]);
    });
  });
}

void _ignoreShow(int index) {}

void _ignoreClose() {}

/// The split view over generated pictures, with thumbnails decoded at 300 px
/// so they keep the pictures' exact aspect ratio.
Future<void> _pumpFlightHost(
  WidgetTester tester, {
  required List<BookImage> images,
  bool disableAnimations = false,
  bool splitEnabled = true,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: _FlightSplitHost(images: images, splitEnabled: splitEnabled),
      ),
    ),
  );
}

class _FlightSplitHost extends StatefulWidget {
  const _FlightSplitHost({required this.images, required this.splitEnabled});

  final List<BookImage> images;
  final bool splitEnabled;

  @override
  State<_FlightSplitHost> createState() => _FlightSplitHostState();
}

class _FlightSplitHostState extends State<_FlightSplitHost> {
  int? shown;

  @override
  Widget build(BuildContext context) {
    return TabletSplitView(
      title: 'Split title',
      sidebar: const Text('SIDEBAR'),
      sidebarWidth: 300,
      images: widget.images,
      emptyState: const Text('EMPTY'),
      closedColumns: 4,
      cacheImageWidth: 300,
      shownIndex: shown,
      splitEnabled: widget.splitEnabled,
      onShow: (i) => setState(() => shown = i),
      onClose: () => setState(() => shown = null),
    );
  }
}

/// The number of cells in the gallery's first row, from the drawn rects.
int _perRow(WidgetTester tester) {
  final top = tester.getRect(_cell(1)).top;
  var n = 1;
  while (_cell(n + 1).evaluate().isNotEmpty &&
      (tester.getRect(_cell(n + 1)).top - top).abs() < 0.5) {
    n++;
  }
  return n;
}

class _ZoomSplitHost extends StatefulWidget {
  const _ZoomSplitHost({
    required this.images,
    required this.closedColumns,
    required this.openColumns,
    required this.closedColumnLevels,
    required this.onLevelChanged,
  });

  final List<BookImage> images;
  final int closedColumns;
  final int openColumns;
  final List<int> closedColumnLevels;
  final ValueChanged<int>? onLevelChanged;

  @override
  State<_ZoomSplitHost> createState() => _ZoomSplitHostState();
}

class _ZoomSplitHostState extends State<_ZoomSplitHost> {
  int? shown;

  @override
  Widget build(BuildContext context) {
    return TabletSplitView(
      title: 'Split title',
      sidebar: const Text('SIDEBAR'),
      sidebarWidth: 300,
      images: widget.images,
      emptyState: const Text('EMPTY'),
      closedColumns: widget.closedColumns,
      openColumns: widget.openColumns,
      closedColumnLevels: widget.closedColumnLevels,
      onLevelChanged: widget.onLevelChanged,
      cacheImageWidth: 100,
      shownIndex: shown,
      onShow: (i) => setState(() => shown = i),
      onClose: () => setState(() => shown = null),
    );
  }
}
