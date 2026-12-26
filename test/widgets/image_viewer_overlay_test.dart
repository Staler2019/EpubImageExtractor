import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/utils/hero_rect.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';
import 'package:epud_image_extractor/widgets/image_viewer_overlay.dart';

import '../helpers/png_fixture.dart';

class _FakeSelector implements DirectorySelector {
  @override
  Future<String?> selectDirectory(BuildContext context) async => '/out';
}

final _images = [
  for (var i = 1; i <= 3; i++)
    BookImage(
      id: 'image$i',
      name: 'test_image$i.jpg',
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3, 4]),
    ),
];

/// Keeps the shown index the way the home screen does.
class _Host extends StatefulWidget {
  const _Host({super.key, this.initial, this.disableAnimations = false});

  final int? initial;
  final bool disableAnimations;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late int? shown = widget.initial;
  int closes = 0;
  int belowTaps = 0;
  final changes = <int>[];

  void show(int? i) => setState(() => shown = i);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: widget.disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: Stack(
          children: [
            Center(
              child: TextButton(
                onPressed: () => belowTaps++,
                child: const Text('below'),
              ),
            ),
            Positioned.fill(
              child: ImageViewerOverlay(
                images: _images,
                shownIndex: shown,
                onIndexChanged: (i) {
                  changes.add(i);
                  setState(() => shown = i);
                },
                onClose: () {
                  closes++;
                  setState(() => shown = null);
                },
                repository: const EpubRepository(),
                directorySelector: _FakeSelector(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  final key = GlobalKey<_HostState>();

  Future<void> pumpHost(
    WidgetTester tester, {
    int? initial,
    bool disableAnimations = false,
  }) async {
    tester.view.physicalSize = const Size(384, 854);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _Host(key: key, initial: initial, disableAnimations: disableAnimations),
    );
  }

  double opacity(WidgetTester tester) => tester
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

  testWidgets('(a) no shown index builds nothing', (tester) async {
    await pumpHost(tester);
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('(b) showing fades in over 400 ms with the strip', (
    tester,
  ) async {
    await pumpHost(tester);
    key.currentState!.show(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), greaterThan(0));
    expect(opacity(tester), lessThan(1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 1);
    expect(find.text('Image 2 of 3'), findsOneWidget);
    expect(find.byKey(const Key('viewer-thumb-0')), findsOneWidget);
  });

  testWidgets('(c) Close reports at once, fades out over 200 ms, '
      'and blocks taps meanwhile', (tester) async {
    await pumpHost(tester);
    key.currentState!.show(1);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    expect(key.currentState!.closes, 1);
    expect(key.currentState!.shown, isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(opacity(tester), greaterThan(0));
    expect(opacity(tester), lessThan(1));
    await tester.tap(find.byTooltip('Next image'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Image 2 of 3'), findsOneWidget);
    expect(key.currentState!.changes, isEmpty);
    expect(key.currentState!.shown, isNull);
    await tester.tapAt(tester.getCenter(find.text('below')));
    await tester.pump();
    expect(key.currentState!.belowTaps, 0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(key.currentState!.closes, 1);
  });

  testWidgets('(d) system back closes the same way', (tester) async {
    await pumpHost(tester);
    key.currentState!.show(0);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    expect(key.currentState!.closes, 1);
    expect(key.currentState!.shown, isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ImageViewerScreen), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewerScreen), findsNothing);
  });

  testWidgets('(e) mounted with a shown index appears at once', (tester) async {
    await pumpHost(tester, initial: 2);
    expect(opacity(tester), 1);
    expect(find.text('Image 3 of 3'), findsOneWidget);
  });

  testWidgets('(f) the host clearing the index removes it on the next frame', (
    tester,
  ) async {
    await pumpHost(tester);
    key.currentState!.show(1);
    await tester.pumpAndSettle();
    key.currentState!.show(null);
    await tester.pump();
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(key.currentState!.closes, 0);
  });

  testWidgets('(g) Next reports the new index to the host', (tester) async {
    await pumpHost(tester);
    key.currentState!.show(1);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(key.currentState!.changes, [2]);
    expect(key.currentState!.shown, 2);
    expect(find.text('Image 3 of 3'), findsOneWidget);
  });

  testWidgets('(h) with animations disabled open and close take one frame', (
    tester,
  ) async {
    await pumpHost(tester, disableAnimations: true);
    key.currentState!.show(1);
    await tester.pump();
    expect(opacity(tester), 1);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(key.currentState!.closes, 1);
  });

  group('flight', () {
    const picture = Size(300, 400);
    final flight = find.byKey(const Key('hero-flight'));
    final area = find.byKey(const Key('viewer-picture-area'));
    Finder cell(int n) => find.bySemanticsLabel('Open image $n');

    late List<BookImage> pngs;
    late ImageGridProbe probe;

    Future<void> pumpFlightHost(
      WidgetTester tester, {
      bool disableAnimations = false,
      bool attachGrid = true,
    }) async {
      tester.view.physicalSize = const Size(384, 854);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final png = await makePng(tester, 300, 400);
      pngs = [
        for (var i = 1; i <= 3; i++)
          BookImage(
            id: 'image$i',
            name: 'test_image$i.png',
            mimeType: 'image/png',
            data: Uint8List.fromList(png),
          ),
      ];
      probe = ImageGridProbe();
      final gridProbe = attachGrid ? probe : ImageGridProbe();
      await tester.pumpWidget(
        _FlightHost(
          images: pngs,
          gridProbe: gridProbe,
          overlayProbe: probe,
          disableAnimations: disableAnimations,
        ),
      );
      await precacheThumbnails(tester, tester.element(find.byType(GridView)), [
        for (var i = 0; i < pngs.length; i++) gridProbe.thumbnail(i),
      ]);
    }

    /// The rects of the flight's clipRect and drawImageRect, in global
    /// coordinates; null fields when it drew no picture.
    ({Rect? clip, Rect? dst}) painted(WidgetTester tester) {
      Rect? clip;
      Rect? dst;
      expect(
        flight,
        paints..everything((method, args) {
          if (method == #clipRect && clip == null) clip = args[0] as Rect;
          if (method == #drawImageRect && dst == null) dst = args[2] as Rect;
          return true;
        }),
      );
      final origin = tester.getTopLeft(flight);
      return (clip: clip?.shift(origin), dst: dst?.shift(origin));
    }

    Rect fitted(WidgetTester tester) =>
        containFitRect(picture, tester.getRect(area));

    /// Where [dst] lies between [from] (0) and [to] (1); fails unless [dst]
    /// is that lerp.
    double progressBetween(Rect dst, Rect from, Rect to) {
      final p = (dst.width - from.width) / (to.width - from.width);
      final expected = Rect.lerp(from, to, p)!;
      expect(dst.left, closeTo(expected.left, 0.5));
      expect(dst.top, closeTo(expected.top, 0.5));
      expect(dst.right, closeTo(expected.right, 0.5));
      expect(dst.bottom, closeTo(expected.bottom, 0.5));
      return p;
    }

    Finder hiddenCurrentImage() => find.ancestor(
      of: find.descendant(
        of: find.byKey(const Key('viewer-current-transform')),
        matching: find.byType(Image),
      ),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
    );

    testWidgets('(a) opening flies the thumbnail from its cell', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      final from = tester.getRect(cell(2));
      await tester.tap(cell(2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final dst = painted(tester).dst;
      expect(dst, isNotNull);
      final p = progressBetween(dst!, from, fitted(tester));
      expect(p, greaterThan(0));
      expect(p, lessThan(1));
      expect(hiddenCurrentImage(), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('(b) once settled there is no flight and the picture shows', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
      expect(hiddenCurrentImage(), findsNothing);
    });

    testWidgets('(c) Close flies the picture back towards its cell', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      final to = tester.getRect(cell(2));
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final p1 = progressBetween(painted(tester).dst!, to, fitted(tester));
      await tester.pump(const Duration(milliseconds: 50));
      final p2 = progressBetween(painted(tester).dst!, to, fitted(tester));
      expect(p1, lessThan(1));
      expect(p2, greaterThan(0));
      expect(p2, lessThan(p1));
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
    });

    testWidgets('(d) after paging, Close flies to the current cell', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
      final to = tester.getRect(cell(3));
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final p = progressBetween(painted(tester).dst!, to, fitted(tester));
      expect(p, greaterThan(0));
      expect(p, lessThan(1));
      await tester.pumpAndSettle();
    });

    testWidgets('(e) with animations disabled there is no flight', (
      tester,
    ) async {
      await pumpFlightHost(tester, disableAnimations: true);
      await tester.tap(cell(2));
      await tester.pump();
      expect(flight, findsNothing);
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(flight, findsNothing);
    });

    testWidgets('(f) a cell not on screen only fades', (tester) async {
      await pumpFlightHost(tester, attachGrid: false);
      await tester.tap(cell(2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(flight, findsNothing);
      expect(hiddenCurrentImage(), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('(g) a drag-down release flies from the dragged picture', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      final g = await tester.startGesture(const Offset(192, 300));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      final m = tester
          .widget<Transform>(find.byKey(const Key('viewer-current-transform')))
          .transform
          .storage;
      final box = tester.getRect(area);
      await g.up();
      await tester.pump();
      final s = m[0];
      expect(s, lessThan(1));
      final fit = containFitRect(picture, Offset.zero & box.size);
      final expected = Rect.fromLTWH(
        fit.left * s + m[12],
        fit.top * s + m[13],
        fit.width * s,
        fit.height * s,
      ).shift(box.topLeft);
      final dst = painted(tester).dst!;
      expect(dst.left, closeTo(expected.left, 0.5));
      expect(dst.top, closeTo(expected.top, 0.5));
      expect(dst.right, closeTo(expected.right, 0.5));
      expect(dst.bottom, closeTo(expected.bottom, 0.5));
      await tester.pumpAndSettle();
    });

    testWidgets('(h) Close after zooming clips the flight to the area', (
      tester,
    ) async {
      await pumpFlightHost(tester);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      final box = tester.getRect(area);
      final c = box.center;
      final a = await tester.startGesture(c - const Offset(40, 0));
      final b = await tester.startGesture(c + const Offset(40, 0));
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-4, 0));
        await b.moveBy(const Offset(4, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      final p = painted(tester);
      final roomy = box.inflate(0.5);
      expect(roomy.contains(p.clip!.topLeft), isTrue);
      expect(roomy.contains(p.clip!.bottomRight), isTrue);
      expect(p.dst!.width, greaterThan(box.width));
      await tester.pumpAndSettle();
    });
  });
}

/// The overlay over a real gallery, the way the phone layout stacks them.
class _FlightHost extends StatefulWidget {
  const _FlightHost({
    required this.images,
    required this.gridProbe,
    required this.overlayProbe,
    this.disableAnimations = false,
  });

  final List<BookImage> images;
  final ImageGridProbe gridProbe;
  final ImageGridProbe overlayProbe;
  final bool disableAnimations;

  @override
  State<_FlightHost> createState() => _FlightHostState();
}

class _FlightHostState extends State<_FlightHost> {
  int? shown;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: widget.disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.only(top: 80),
                child: ImageGrid(
                  images: widget.images,
                  probe: widget.gridProbe,
                  selectedIndex: shown,
                  showRing: false,
                  onOpen: (i) => setState(() => shown = i),
                ),
              ),
            ),
            Positioned.fill(
              child: ImageViewerOverlay(
                images: widget.images,
                shownIndex: shown,
                gridProbe: widget.overlayProbe,
                onIndexChanged: (i) => setState(() => shown = i),
                onClose: () => setState(() => shown = null),
                repository: const EpubRepository(),
                directorySelector: _FakeSelector(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
