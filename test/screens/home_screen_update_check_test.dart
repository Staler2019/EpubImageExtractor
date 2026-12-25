import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:epud_image_extractor/models/update_state.dart';
import 'package:epud_image_extractor/providers/update_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/widgets/update_prompt.dart';

class _CountingUpdateNotifier extends UpdateNotifier {
  int checks = 0;

  @override
  UpdateState build() => UpdateState.idle();

  @override
  Future<void> checkForUpdate() async => checks++;
}

void main() {
  Future<_CountingUpdateNotifier> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updateProvider.overrideWith(_CountingUpdateNotifier.new)],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    return container.read(updateProvider.notifier) as _CountingUpdateNotifier;
  }

  testWidgets('wraps the screen in UpdatePrompt', (tester) async {
    await pumpHome(tester);
    expect(
      find.ancestor(
        of: find.byType(Scaffold),
        matching: find.byType(UpdatePrompt),
      ),
      findsOneWidget,
    );
  });

  testWidgets('checks for an update once on Android', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final notifier = await pumpHome(tester);
      expect(notifier.checks, 1);

      // Rebuilds do not check again.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [updateProvider.overrideWith(_CountingUpdateNotifier.new)],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pump();
      expect(notifier.checks, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('does not check off Android', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final notifier = await pumpHome(tester);
      expect(notifier.checks, 0);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
