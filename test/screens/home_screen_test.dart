import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

/// A stubbed EpubNotifier that starts with a pre-seeded EpubState.
class _StubbedEpubNotifier extends EpubNotifier {
  _StubbedEpubNotifier(this._seed);
  final EpubState _seed;

  @override
  EpubState build() => _seed;

  /// Replaces the state, as a new extraction result would.
  void seed(EpubState next) => state = next;
}

/// Seeds a successful extraction with [count] images so the grid can scroll.
EpubState _stateWithImages(int count) {
  return EpubState(
    selectedBook: BookModel(
      title: 'Test Book',
      author: 'Test Author',
      filePath: '/path/to/test.epub',
    ),
    filePath: '/path/to/test.epub',
    extraction: ExtractionResult.success(
      images: List.generate(
        count,
        (index) => BookImage(
          id: 'img-$index',
          name: 'image-$index.jpg',
          mimeType: 'image/jpeg',
          data: Uint8List.fromList([1, 2, 3, 4]),
        ),
      ),
      message: 'ok',
    ),
  );
}

/// Renders [HomeScreen] at a phone-sized surface (below the 600dp breakpoint).
Future<void> _pumpPhoneHome(WidgetTester tester, EpubState seed) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [epubProvider.overrideWith(() => _StubbedEpubNotifier(seed))],
      child: const MaterialApp(home: HomeScreen()),
    ),
  );
  await tester.pump();
}

Future<void> _pumpPhoneHomeAt(
  WidgetTester tester,
  EpubState seed,
  Size size,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [epubProvider.overrideWith(() => _StubbedEpubNotifier(seed))],
      child: const MaterialApp(home: HomeScreen()),
    ),
  );
  await tester.pump();
}

void main() {
  group('HomeScreen', () {
    testWidgets('displays initial state with select EPUB button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: HomeScreen())),
      );

      // Verify initial UI elements
      expect(find.text('EPUB Image Extractor'), findsOneWidget);
      expect(
        find.text('Select an EPUB file to extract images'),
        findsOneWidget,
      );
      expect(find.text('Select EPUB'), findsOneWidget);
      expect(find.byIcon(Icons.file_open), findsOneWidget);
    });

    testWidgets('displays EPUB info when book is selected', (
      WidgetTester tester,
    ) async {
      final testBook = BookModel(
        title: 'Test Book',
        author: 'Test Author',
        filePath: '/path/to/test.epub',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(
              () => _StubbedEpubNotifier(EpubState(selectedBook: testBook)),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      // At the default 800dp test width the sidebar layout is used, which shows
      // the raw field values without "Title:" / "Author:" prefixes.
      expect(find.text('Test Book'), findsOneWidget);
      expect(find.text('Test Author'), findsOneWidget);
      // The file path is a file_picker cache location on Android and carries no
      // meaning for the user, so it must not be rendered.
      expect(find.text('/path/to/test.epub'), findsNothing);

      // Verify action buttons are available
      expect(find.text('Extract Images'), findsOneWidget);
      expect(find.text('Save All'), findsOneWidget);
    });

    testWidgets('displays extraction status when available', (
      WidgetTester tester,
    ) async {
      final testBook = BookModel(
        title: 'Test Book',
        author: 'Test Author',
        filePath: '/path/to/test.epub',
      );

      final testImage = BookImage(
        id: 'image1',
        name: 'test_image.jpg',
        mimeType: 'image/jpeg',
        data: Uint8List.fromList([1, 2, 3, 4]),
      );

      final extractionResult = ExtractionResult.success(
        images: [testImage],
        message: 'Successfully extracted 1 image',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(
              () => _StubbedEpubNotifier(
                EpubState(selectedBook: testBook, extraction: extractionResult),
              ),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      // Verify extraction status is displayed
      expect(find.textContaining('Successfully extracted'), findsOneWidget);

      // Verify image grid is displayed
      expect(find.byType(ImageGrid), findsOneWidget);
    });

    testWidgets('displays saving indicator when isSaving is true', (
      WidgetTester tester,
    ) async {
      final testBook = BookModel(
        title: 'Test Book',
        author: 'Test Author',
        filePath: '/path/to/test.epub',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(
              () => _StubbedEpubNotifier(
                EpubState(selectedBook: testBook, isSaving: true),
              ),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      expect(find.text('Saving images...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('displays failure message when extraction fails', (
      WidgetTester tester,
    ) async {
      final testBook = BookModel(
        title: 'Test Book',
        author: 'Test Author',
        filePath: '/path/to/test.epub',
      );

      final failureResult = ExtractionResult.failure(
        message: 'Failed to extract images: file not found',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(
              () => _StubbedEpubNotifier(
                EpubState(selectedBook: testBook, extraction: failureResult),
              ),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      expect(find.textContaining('Failed to extract images'), findsOneWidget);
    });

    testWidgets('Save All button is disabled when no images are extracted', (
      WidgetTester tester,
    ) async {
      final testBook = BookModel(
        title: 'Test Book',
        author: 'Test Author',
        filePath: '/path/to/test.epub',
      );

      final extractionResult = ExtractionResult.success(
        images: [],
        message: 'Successfully extracted 0 images',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            epubProvider.overrideWith(
              () => _StubbedEpubNotifier(
                EpubState(selectedBook: testBook, extraction: extractionResult),
              ),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      final saveButtonFinder = find.text('Save All');
      expect(saveButtonFinder, findsOneWidget);

      // canSave is false for empty images; tap should be a no-op
      await tester.tap(saveButtonFinder);
      await tester.pump();
    });
  });

  group('HomeScreen phone book-info collapsing', () {
    testWidgets('starts expanded and shows the full book info', (tester) async {
      await _pumpPhoneHome(tester, _stateWithImages(20));

      expect(find.byKey(HomeScreen.bookInfoExpandedKey), findsOneWidget);
      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsNothing);
      expect(find.text('Test Author'), findsOneWidget);
    });

    testWidgets('collapses the book info when the grid scrolls down', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(20));

      await tester.drag(find.byType(ImageGrid), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsOneWidget);
      expect(find.text('Test Author'), findsNothing);
      // The title stays visible so the user never loses track of the book.
      expect(find.text('Test Book'), findsOneWidget);
    });

    testWidgets('stays collapsed while scrolling up short of the top', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(40));

      await tester.drag(find.byType(ImageGrid), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsOneWidget);

      // Scrolling up without reaching the top must NOT expand the header —
      // the header is tied to the grid's top boundary, not to drag direction.
      await tester.drag(find.byType(ImageGrid), const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsOneWidget);
      expect(find.byKey(HomeScreen.bookInfoExpandedKey), findsNothing);
    });

    testWidgets('collapses as soon as the grid leaves the top boundary', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(40));

      // A small nudge away from the top is enough — no direction tracking.
      await tester.drag(find.byType(ImageGrid), const Offset(0, -40));
      await tester.pumpAndSettle();

      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsOneWidget);
    });

    testWidgets('expands again when the grid scrolls back up', (tester) async {
      await _pumpPhoneHome(tester, _stateWithImages(20));

      await tester.drag(find.byType(ImageGrid), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsOneWidget);

      // Overshoot upwards so the grid lands back on its top boundary.
      await tester.drag(find.byType(ImageGrid), const Offset(0, 900));
      await tester.pumpAndSettle();

      expect(find.byKey(HomeScreen.bookInfoExpandedKey), findsOneWidget);
      expect(find.text('Test Author'), findsOneWidget);
    });

    testWidgets('stays expanded when there are no images to scroll', (
      tester,
    ) async {
      await _pumpPhoneHome(
        tester,
        EpubState(
          selectedBook: BookModel(
            title: 'Test Book',
            author: 'Test Author',
            filePath: '/path/to/test.epub',
          ),
          filePath: '/path/to/test.epub',
        ),
      );

      expect(find.byKey(HomeScreen.bookInfoExpandedKey), findsOneWidget);
      expect(find.byKey(HomeScreen.bookInfoCollapsedKey), findsNothing);
    });

    testWidgets('collapsed header shows the title only', (tester) async {
      await _pumpPhoneHome(tester, _stateWithImages(20));

      await tester.drag(find.byType(ImageGrid), const Offset(0, -300));
      await tester.pumpAndSettle();

      final collapsed = find.byKey(HomeScreen.bookInfoCollapsedKey);
      expect(
        find.descendant(of: collapsed, matching: find.byType(IconButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: collapsed, matching: find.text('Test Book')),
        findsOneWidget,
      );
    });

    testWidgets('while collapsed, Extract and Save stay reachable in the bar', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(20));

      await tester.drag(find.byType(ImageGrid), const Offset(0, -300));
      await tester.pumpAndSettle();

      final bar = find.byType(BottomAppBar);
      expect(
        find.descendant(of: bar, matching: find.byTooltip('Extract Images')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Save All')),
        findsOneWidget,
      );
    });
  });

  group('HomeScreen phone action bar', () {
    final book = BookModel(
      title: 'Test Book',
      author: 'Test Author',
      filePath: '/path/to/test.epub',
    );
    final bar = find.byType(BottomAppBar);

    Finder inBar(Finder f) => find.descendant(of: bar, matching: f);

    FilledButton primary(WidgetTester tester) {
      final f = inBar(find.byWidgetPredicate((w) => w is FilledButton));
      expect(f, findsOneWidget);
      return tester.widget<FilledButton>(f);
    }

    testWidgets('AppBar holds only the title, no Theme button', (tester) async {
      await _pumpPhoneHome(tester, const EpubState());

      final appBar = find.byType(AppBar);
      expect(
        find.descendant(of: appBar, matching: find.byTooltip('Theme')),
        findsNothing,
      );
      expect(inBar(find.byTooltip('Theme')), findsOneWidget);
    });

    testWidgets('no book: Theme on the left, Select EPUB primary', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, const EpubState());

      expect(inBar(find.byTooltip('Theme')), findsOneWidget);
      expect(inBar(find.byTooltip('Change EPUB')), findsNothing);
      expect(inBar(find.byTooltip('Extract Images')), findsNothing);
      expect(inBar(find.text('Select EPUB')), findsOneWidget);
      expect(inBar(find.byIcon(Icons.file_open)), findsOneWidget);
      expect(primary(tester).onPressed, isNotNull);
      expect(
        find.text('Select an EPUB file to extract images'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    });

    testWidgets('book without extraction: Extract primary, Save not shown', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, EpubState(selectedBook: book));

      expect(inBar(find.byTooltip('Change EPUB')), findsOneWidget);
      expect(inBar(find.byTooltip('Theme')), findsOneWidget);
      expect(inBar(find.byTooltip('Extract Images')), findsNothing);
      expect(inBar(find.text('Extract Images')), findsOneWidget);
      expect(inBar(find.byIcon(Icons.image_search)), findsOneWidget);
      expect(inBar(find.text('Save All')), findsNothing);
      expect(primary(tester).onPressed, isNotNull);
    });

    testWidgets('extraction failure: Extract primary stays enabled', (
      tester,
    ) async {
      await _pumpPhoneHome(
        tester,
        EpubState(
          selectedBook: book,
          extraction: ExtractionResult.failure(message: 'boom'),
        ),
      );

      expect(inBar(find.byTooltip('Change EPUB')), findsOneWidget);
      expect(inBar(find.text('Extract Images')), findsOneWidget);
      expect(inBar(find.text('Save All')), findsNothing);
      expect(primary(tester).onPressed, isNotNull);
    });

    testWidgets('extraction in progress: Extract primary disabled', (
      tester,
    ) async {
      await _pumpPhoneHome(
        tester,
        EpubState(
          selectedBook: book,
          extraction: ExtractionResult.inProgress(message: 'working'),
        ),
      );

      expect(inBar(find.byTooltip('Change EPUB')), findsOneWidget);
      expect(inBar(find.byTooltip('Extract Images')), findsNothing);
      expect(inBar(find.text('Extract Images')), findsOneWidget);
      expect(primary(tester).onPressed, isNull);
    });

    testWidgets('success: Extract icon on the left, Save primary enabled', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(3));

      expect(inBar(find.byTooltip('Change EPUB')), findsOneWidget);
      expect(inBar(find.byTooltip('Extract Images')), findsOneWidget);
      expect(inBar(find.byTooltip('Theme')), findsOneWidget);
      expect(inBar(find.text('Extract Images')), findsNothing);
      expect(inBar(find.text('Save All')), findsOneWidget);
      expect(inBar(find.byIcon(Icons.save_alt)), findsOneWidget);
      expect(primary(tester).onPressed, isNotNull);
    });

    testWidgets('success while saving: Save primary disabled', (tester) async {
      await _pumpPhoneHome(
        tester,
        _stateWithImages(3).copyWith(isSaving: true),
      );

      expect(inBar(find.text('Save All')), findsOneWidget);
      expect(primary(tester).onPressed, isNull);
    });

    testWidgets('success with 0 images: Save primary disabled', (tester) async {
      await _pumpPhoneHome(tester, _stateWithImages(0));

      expect(inBar(find.byTooltip('Change EPUB')), findsOneWidget);
      expect(inBar(find.byTooltip('Extract Images')), findsOneWidget);
      expect(inBar(find.text('Save All')), findsOneWidget);
      expect(primary(tester).onPressed, isNull);
    });

    testWidgets('book header shows prefix-free author and image count', (
      tester,
    ) async {
      await _pumpPhoneHome(tester, _stateWithImages(3));

      expect(find.text('Test Book'), findsOneWidget);
      expect(find.text('Test Author'), findsOneWidget);
      expect(find.text('3 images found'), findsOneWidget);
      expect(find.text('Change EPUB'), findsNothing);
    });

    bool labelExceeded(WidgetTester tester, String label) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: bar, matching: find.text(label)),
      );
      return paragraph.didExceedMaxLines;
    }

    testWidgets('success at 384 dp: Save All label is not truncated', (
      tester,
    ) async {
      await _pumpPhoneHomeAt(tester, _stateWithImages(3), const Size(384, 854));

      expect(labelExceeded(tester, 'Save All'), isFalse);
    });

    testWidgets('book at 412 dp: Extract Images label is not truncated', (
      tester,
    ) async {
      await _pumpPhoneHomeAt(
        tester,
        EpubState(selectedBook: book, filePath: '/path/to/test.epub'),
        const Size(412, 915),
      );

      expect(labelExceeded(tester, 'Extract Images'), isFalse);
    });
  });

  group('HomeScreen phone viewer layer', () {
    const portrait = Size(412, 915);
    const landscape = Size(915, 412);

    final strip = find.byKey(const Key('viewer-thumb-0'));
    final pane = find.byKey(const Key('split-pane'));

    Finder ring(WidgetTester tester, int n) {
      final primary = Theme.of(
        tester.element(find.byType(GridView)),
      ).colorScheme.primary;
      return find.descendant(
        of: find.bySemanticsLabel('Open image $n'),
        matching: find.byWidgetPredicate((w) {
          if (w is! Container) return false;
          final d = w.foregroundDecoration;
          if (d is! BoxDecoration) return false;
          final b = d.border;
          return b is Border && b.top.width == 3 && b.top.color == primary;
        }),
      );
    }

    testWidgets('a tap opens the layer with the strip over the whole page', (
      tester,
    ) async {
      await _pumpPhoneHomeAt(tester, _stateWithImages(6), portrait);
      final barCentre = tester.getCenter(find.text('Save All'));
      await tester.tap(find.bySemanticsLabel('Open image 2'));
      await tester.pumpAndSettle();

      expect(find.byType(ImageViewerScreen), findsOneWidget);
      expect(strip, findsOneWidget);
      expect(find.text('Image 2 of 6'), findsOneWidget);
      expect(find.text('EPUB Image Extractor').hitTestable(), findsNothing);
      expect(find.text('Save All').hitTestable(), findsNothing);

      final result = HitTestResult();
      tester.binding.hitTestInView(result, barCentre, tester.view.viewId);
      final viewer = tester.renderObject(find.byType(ImageViewerScreen));
      expect(result.path.any((e) => e.target == viewer), isTrue);
    });

    testWidgets('rotating keeps the picture both ways', (tester) async {
      await _pumpPhoneHomeAt(tester, _stateWithImages(6), portrait);
      await tester.tap(find.bySemanticsLabel('Open image 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 6'), findsOneWidget);

      tester.view.physicalSize = landscape;
      await tester.pump();
      expect(pane, findsOneWidget);
      expect(strip, findsNothing);
      expect(find.text('Image 3 of 6'), findsOneWidget);

      tester.view.physicalSize = portrait;
      await tester.pump();
      expect(pane, findsNothing);
      expect(strip, findsOneWidget);
      expect(find.text('Image 3 of 6'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new extraction result clears the shown picture', (
      tester,
    ) async {
      await _pumpPhoneHomeAt(tester, _stateWithImages(6), portrait);
      await tester.tap(find.bySemanticsLabel('Open image 2'));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      (container.read(epubProvider.notifier) as _StubbedEpubNotifier).seed(
        _stateWithImages(4),
      );
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shown cell has no ring while the layer fades in', (
      tester,
    ) async {
      await _pumpPhoneHomeAt(tester, _stateWithImages(6), portrait);
      await tester.tap(find.bySemanticsLabel('Open image 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      expect(ring(tester, 2), findsNothing);
      await tester.pumpAndSettle();
    });
  });
}
