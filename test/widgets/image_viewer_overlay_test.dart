import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/widgets/image_viewer_overlay.dart';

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
}
