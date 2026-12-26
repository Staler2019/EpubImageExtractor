import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';

class _StubbedEpubNotifier extends EpubNotifier {
  _StubbedEpubNotifier(this._seed);
  final EpubState _seed;

  @override
  EpubState build() => _seed;
}

Future<void> _pumpDesktopHome(WidgetTester tester, EpubState seed) async {
  tester.view.physicalSize = const Size(1280, 800);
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
  final book = BookModel(
    title: 'Test Book',
    author: 'Test Author',
    filePath: '/path/to/test.epub',
  );

  group('HomeScreen sidebar with a book', () {
    testWidgets('icon row sits above Extract and Save at the sidebar bottom', (
      tester,
    ) async {
      await _pumpDesktopHome(tester, EpubState(selectedBook: book));

      final change = find.widgetWithIcon(IconButton, Icons.refresh);
      final theme = find.descendant(
        of: find.byType(PopupMenuButton<ThemeMode>),
        matching: find.byType(IconButton),
      );
      expect(change, findsOneWidget);
      expect(theme, findsOneWidget);
      expect(find.byTooltip('Change EPUB'), findsOneWidget);
      expect(find.byTooltip('Theme'), findsOneWidget);

      expect(tester.getSize(change), const Size(48, 48));
      expect(tester.getSize(theme), const Size(48, 48));
      // Same Row: same top edge.
      expect(tester.getTopLeft(change).dy, tester.getTopLeft(theme).dy);

      final extract = find.text('Extract Images');
      final save = find.text('Save All');
      expect(extract, findsOneWidget);
      expect(save, findsOneWidget);
      expect(
        tester.getBottomLeft(change).dy,
        lessThanOrEqualTo(tester.getTopLeft(extract).dy),
      );
      expect(
        tester.getTopLeft(extract).dy,
        lessThan(tester.getTopLeft(save).dy),
      );

      // The button group is pinned at the bottom of the sidebar.
      final saveButton = find.ancestor(
        of: save,
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      );
      expect(800 - tester.getBottomLeft(saveButton).dy, lessThanOrEqualTo(24));
    });

    testWidgets('Change EPUB text button is gone and AppBar has no actions', (
      tester,
    ) async {
      await _pumpDesktopHome(tester, EpubState(selectedBook: book));

      expect(find.text('Change EPUB'), findsNothing);
      final appBar = find.byType(AppBar);
      expect(
        find.descendant(of: appBar, matching: find.byTooltip('Theme')),
        findsNothing,
      );
      expect(
        find.descendant(of: appBar, matching: find.byType(IconButton)),
        findsNothing,
      );
    });
  });

  group('HomeScreen sidebar without a book', () {
    testWidgets('Theme icon sits above Select EPUB inside the sidebar', (
      tester,
    ) async {
      await _pumpDesktopHome(tester, const EpubState());

      final theme = find.byTooltip('Theme');
      expect(theme, findsOneWidget);
      expect(find.byTooltip('Change EPUB'), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: theme),
        findsNothing,
      );

      final select = find.text('Select EPUB');
      expect(select, findsOneWidget);
      expect(
        tester.getBottomLeft(theme).dy,
        lessThanOrEqualTo(tester.getTopLeft(select).dy),
      );
      // Inside the 300dp desktop sidebar.
      expect(tester.getTopLeft(theme).dx, lessThan(300));
    });
  });
}
