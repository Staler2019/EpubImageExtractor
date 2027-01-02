import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:epud_image_extractor/models/app_release.dart';
import 'package:epud_image_extractor/models/update_state.dart';
import 'package:epud_image_extractor/providers/update_providers.dart';
import 'package:epud_image_extractor/widgets/update_prompt.dart';

final _release = AppRelease(
  major: 1,
  minor: 2,
  patch: 0,
  tag: 'v1.2.0',
  notes: '- Faster extraction\n- New updater',
  apkUrl: Uri.parse('https://example.invalid/app-release.apk'),
  apkSize: 10,
  sha256: 'a' * 64,
);

class _FakeUpdateNotifier extends UpdateNotifier {
  int accepts = 0;
  int dismisses = 0;
  int installs = 0;

  @override
  UpdateState build() => UpdateState.idle();

  void set(UpdateState value) => state = value;

  @override
  Future<void> accept() async => accepts++;

  @override
  void dismiss() => dismisses++;

  @override
  Future<void> install() async => installs++;
}

void main() {
  Future<_FakeUpdateNotifier> pumpPrompt(
    WidgetTester tester, {
    Widget child = const Scaffold(body: Text('home body')),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updateProvider.overrideWith(_FakeUpdateNotifier.new)],
        child: MaterialApp(home: UpdatePrompt(child: child)),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UpdatePrompt)),
    );
    return container.read(updateProvider.notifier) as _FakeUpdateNotifier;
  }

  testWidgets('idle shows only the child', (tester) async {
    await pumpPrompt(tester);
    expect(find.text('home body'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('.available shows version, notes and both buttons', (
    tester,
  ) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('有新版本 v1.2.0'), findsOneWidget);
    expect(find.text('- Faster extraction\n- New updater'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, '稍後'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '更新'), findsOneWidget);
  });

  testWidgets('「更新」 closes the dialog and calls accept', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    await tester.tap(find.text('更新'));
    await tester.pumpAndSettle();

    expect(notifier.accepts, 1);
    expect(notifier.dismisses, 0);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('「稍後」 closes the dialog and calls dismiss', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    await tester.tap(find.text('稍後'));
    await tester.pumpAndSettle();

    expect(notifier.dismisses, 1);
    expect(notifier.accepts, 0);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('tapping outside leaves 「有新版本」 open', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(notifier.dismisses, 0);
    expect(notifier.accepts, 0);
  });

  testWidgets('the barrier behind 「有新版本」 offers no dismiss', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    final barrier = tester.widgetList<ModalBarrier>(find.byType(ModalBarrier));
    expect(barrier.last.dismissible, isFalse);
  });

  testWidgets('back leaves 「有新版本」 open', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.available(_release));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(notifier.dismisses, 0);
    expect(notifier.accepts, 0);
  });

  testWidgets('.downloading shows a progress banner', (tester) async {
    final notifier = await pumpPrompt(tester);
    notifier.set(UpdateState.downloading(_release, 0.4));
    await tester.pump();

    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.4);
    expect(find.text('home body'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    notifier.set(UpdateState.idle());
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  group('.readyToInstall', () {
    testWidgets('asks before installing', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.readyToInstall(_release));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('v1.2.0 下載完成')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('按「安裝」後，系統可能會跳出確認畫面。')),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, '稍後'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '安裝'), findsOneWidget);
      expect(notifier.installs, 0);
    });

    testWidgets('tapping outside or back leaves it open', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.readyToInstall(_release));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('v1.2.0 下載完成'), findsOneWidget);
      expect(notifier.installs, 0);
      expect(notifier.dismisses, 0);
      final barrier = tester.widgetList<ModalBarrier>(
        find.byType(ModalBarrier),
      );
      expect(barrier.last.dismissible, isFalse);
    });

    testWidgets('「安裝」 closes it and calls install', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.readyToInstall(_release));
      await tester.pumpAndSettle();

      await tester.tap(find.text('安裝'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(notifier.installs, 1);
      expect(notifier.dismisses, 0);
    });

    testWidgets('「稍後」 closes it and calls dismiss', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.readyToInstall(_release));
      await tester.pumpAndSettle();

      await tester.tap(find.text('稍後'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(notifier.dismisses, 1);
      expect(notifier.installs, 0);
    });
  });

  group('.failure', () {
    const message = '安裝沒有完成，下次開啟 App 會再詢問';

    testWidgets('shows 「更新失敗」 with the message, not a SnackBar', (
      tester,
    ) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.failure(message));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('更新失敗')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(message)),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, '知道了'), findsOneWidget);
    });

    testWidgets('tapping outside or back leaves it open', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.failure(message));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('更新失敗'), findsOneWidget);
      expect(notifier.dismisses, 0);
      final barrier = tester.widgetList<ModalBarrier>(
        find.byType(ModalBarrier),
      );
      expect(barrier.last.dismissible, isFalse);
    });

    testWidgets('「知道了」 closes it and calls dismiss', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.failure(message));
      await tester.pumpAndSettle();

      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(notifier.dismisses, 1);
    });

    testWidgets('sits above a full-screen layer such as the viewer', (
      tester,
    ) async {
      var viewerTaps = 0;
      final notifier = await pumpPrompt(
        tester,
        child: Stack(
          children: [
            const Scaffold(body: Text('home body')),
            // Like ImageViewerOverlay in HomeScreen: a full-screen layer
            // inside UpdatePrompt's child.
            Positioned.fill(
              child: GestureDetector(
                onTap: () => viewerTaps++,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ],
        ),
      );
      notifier.set(UpdateState.failure(message));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(viewerTaps, 0);

      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(notifier.dismisses, 1);
      expect(viewerTaps, 0);
    });

    testWidgets('a second failure shows its message on top', (tester) async {
      final notifier = await pumpPrompt(tester);
      notifier.set(UpdateState.failure('first'));
      await tester.pumpAndSettle();
      notifier.set(UpdateState.failure('second'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNWidgets(2));
      await tester.tap(find.text('知道了').last);
      await tester.pumpAndSettle();
      expect(find.text('second'), findsNothing);
      expect(find.text('first'), findsOneWidget);
    });
  });
}
