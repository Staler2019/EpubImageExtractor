import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/segmentation_consent.dart';
import 'package:epud_image_extractor/providers/cutout_providers.dart';
import 'package:epud_image_extractor/providers/theme_provider.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';

import '../helpers/cutout_fixture.dart';

void main() {
  late FakeSegmentationEngine engine;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = FakeSegmentationEngine()..consentState = SegmentationConsent.given;
  });

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Theme'));
    await tester.pumpAndSettle();
  }

  Future<void> openHome(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [segmentationEngineProvider.overrideWithValue(engine)],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await openMenu(tester);
  }

  final about = find.text('About cutout');
  final entries = find.byWidgetPredicate((w) => w is PopupMenuEntry);

  // The bar of the phone, and the sidebar of the wide layout.
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('(a) About cutout ends the theme menu at $size', (
      tester,
    ) async {
      await openHome(tester, size: size);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(
        find.descendant(
          of: entries.last,
          matching: find.byIcon(Icons.info_outline),
        ),
        findsOneWidget,
      );
      final divider = tester.getTopLeft(find.byType(PopupMenuDivider)).dy;
      expect(tester.getTopLeft(find.text('System')).dy, lessThan(divider));
      expect(tester.getTopLeft(about).dy, greaterThan(divider));
    });
  }

  testWidgets('(b) offered before the consent is given too', (tester) async {
    engine.consentState = SegmentationConsent.needed;
    await openHome(tester);
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(find.text('關於摳圖'), findsOneWidget);
    expect(find.text('撤回同意'), findsNothing);
    expect(engine.grants, 0);
  });

  testWidgets('(c) where nothing is sent, the menu keeps three entries', (
    tester,
  ) async {
    engine.consentState = SegmentationConsent.notNeeded;
    await openHome(tester);
    expect(entries, findsNWidgets(3));
    expect(about, findsNothing);
  });

  testWidgets('(d) About leaves the theme alone', (tester) async {
    await openHome(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
    await openMenu(tester);
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
  });

  testWidgets('(e) withdrawn here, it says so the next time', (tester) async {
    await openHome(tester);
    await tester.tap(about);
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤回同意'));
    await tester.pumpAndSettle();
    expect(engine.withdrawals, 1);
    expect(find.byType(SnackBar), findsNothing);
    await openMenu(tester);
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(find.textContaining('你還沒有同意使用摳圖。'), findsOneWidget);
    expect(find.text('撤回同意'), findsNothing);
  });

  testWidgets('(f) a withdrawal that failed is told in red', (tester) async {
    engine.withdrawal = (saved: true, ended: false);
    await openHome(tester);
    await tester.tap(about);
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤回同意'));
    await tester.pumpAndSettle();
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.backgroundColor, Colors.red);
    expect(find.textContaining('請到系統設定強制停止這個 App。'), findsOneWidget);
  });

  testWidgets('(g) the layout may change under the open menu', (tester) async {
    await openHome(tester);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
