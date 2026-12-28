import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/segmentation_consent.dart';
import 'package:epud_image_extractor/widgets/cutout_consent_dialogs.dart';

import '../helpers/cutout_fixture.dart';

const _onDevice = '摳圖全程在裝置上完成，圖片不會上傳。';
const _statistics =
    '摳圖用的 Google MediaPipe 元件會把使用統計傳給 Google，包括 App 識別碼與版本、'
    '元件版本、作業系統與版本、執行的功能與次數、媒體類型、效能、使用時間和錯誤代碼。'
    'Google 用來衡量效能與用量、除錯、改進和偵測濫用。元件也可能連到 Google 取得更新。'
    '連線時 Google 會看到你的 IP 位址。';
const _withdrawing = '撤回後立刻停止摳圖，還沒送出的統計不會再送。已送出的無法收回。下次長按時再問一次。';
const _notGiven = '你還沒有同意使用摳圖。在圖片檢視器長按圖片時會詢問。';

void main() {
  late FakeSegmentationEngine engine;
  late List<(String, bool)> said;
  late List<String> events;

  setUp(() {
    engine = FakeSegmentationEngine();
    said = [];
    events = [];
  });

  void say(String message, {required bool isError}) =>
      said.add((message, isError));

  Future<List<bool?>> openNotice(WidgetTester tester) async {
    final answers = <bool?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showDialog<bool>(
                context: context,
                builder: (_) => CutoutConsentDialog(engine: engine, say: say),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  Future<void> openAbout(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCutoutAbout(
              context,
              engine: engine,
              say: say,
              onWithdraw: () => events.add('off ${engine.withdrawals}'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('the notice', () {
    testWidgets('(a) tells what is sent, and offers both answers', (
      tester,
    ) async {
      await openNotice(tester);
      expect(find.text('使用摳圖？'), findsOneWidget);
      expect(find.text(_onDevice), findsOneWidget);
      expect(find.text(_statistics), findsOneWidget);
      expect(find.text('Google 的隱私說明'), findsOneWidget);
      expect(find.text('開放原始碼授權'), findsNothing);
      expect(find.widgetWithText(TextButton, '不使用'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '同意並摳圖'), findsOneWidget);
    });

    testWidgets('(b) only the agreeing button agrees', (tester) async {
      var answers = await openNotice(tester);
      await tester.tap(find.text('同意並摳圖'));
      await tester.pumpAndSettle();
      expect(answers, [true]);

      answers = await openNotice(tester);
      await tester.tap(find.text('不使用'));
      await tester.pumpAndSettle();
      expect(answers, [false]);

      answers = await openNotice(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answers, [null]);
    });

    testWidgets('(c) the link opens the page and keeps the notice', (
      tester,
    ) async {
      await openNotice(tester);
      await tester.tap(find.text('Google 的隱私說明'));
      await tester.pumpAndSettle();
      expect(engine.pages, 1);
      expect(said, isEmpty);
      expect(find.byType(CutoutConsentDialog), findsOneWidget);
    });

    testWidgets('(d) without a browser the address is shown', (tester) async {
      engine.hasBrowser = false;
      await openNotice(tester);
      await tester.tap(find.text('Google 的隱私說明'));
      await tester.pumpAndSettle();
      expect(said, [
        (
          '無法開啟瀏覽器：https://developers.google.com/edge/mediapipe/solutions/privacy',
          true,
        ),
      ]);
    });

    testWidgets('(e) fits a small screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await openNotice(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('同意並摳圖'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意並摳圖'));
      await tester.pumpAndSettle();
      expect(find.byType(CutoutConsentDialog), findsNothing);
    });

    testWidgets('(f) as drawn: 310 wide on a phone, 560 at most', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      double width() => tester
          .getSize(
            find
                .descendant(
                  of: find.byType(CutoutConsentDialog),
                  matching: find.byType(Material),
                )
                .first,
          )
          .width;
      tester.view.physicalSize = const Size(390, 844);
      await openNotice(tester);
      expect(width(), 310);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(width(), 560);
    });
  });

  group('about', () {
    testWidgets('(g) with consent it can be withdrawn', (tester) async {
      engine.consentState = SegmentationConsent.given;
      await openAbout(tester);
      expect(find.text('關於摳圖'), findsOneWidget);
      expect(find.text(_onDevice), findsOneWidget);
      expect(find.text(_statistics), findsOneWidget);
      expect(find.text(_withdrawing), findsOneWidget);
      expect(find.text(_notGiven), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, '撤回同意'));
      await tester.pumpAndSettle();
      expect(engine.withdrawals, 1);
      expect(events, ['off 0'], reason: 'the cutout goes first');
      expect(find.byType(AlertDialog), findsNothing);
      expect(said, isEmpty);
    });

    testWidgets('(h) Close withdraws nothing', (tester) async {
      engine.consentState = SegmentationConsent.given;
      await openAbout(tester);
      await tester.tap(find.widgetWithText(FilledButton, '關閉'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(engine.withdrawals, 0);
      expect(events, isEmpty);
    });

    testWidgets('(i) without consent there is nothing to withdraw', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.needed;
      await openAbout(tester);
      expect(find.text(_statistics), findsOneWidget);
      expect(find.text(_notGiven), findsOneWidget);
      expect(find.text(_withdrawing), findsNothing);
      expect(find.text('撤回同意'), findsNothing);
      expect(find.widgetWithText(FilledButton, '關閉'), findsOneWidget);
    });

    testWidgets('(j) the licenses open over it', (tester) async {
      engine.consentState = SegmentationConsent.given;
      await openAbout(tester);
      await tester.tap(find.text('開放原始碼授權'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('關於摳圖'), findsOneWidget);
    });

    testWidgets('(k) an engine that lives on is told in red', (tester) async {
      engine.consentState = SegmentationConsent.given;
      engine.withdrawal = (saved: true, ended: false);
      await openAbout(tester);
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(said, [('同意已撤回，但摳圖元件還在執行。請到系統設定強制停止這個 App。', true)]);
    });

    testWidgets('(l) a withdrawal that is not saved is told in red', (
      tester,
    ) async {
      engine.consentState = SegmentationConsent.given;
      engine.withdrawal = (saved: false, ended: true);
      await openAbout(tester);
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(said, [('撤回沒有存下，重開 App 後同意會恢復。請再試一次。', true)]);
    });

    testWidgets('(m) and can be tried again', (tester) async {
      engine.consentState = SegmentationConsent.withdrawalUnsaved;
      await openAbout(tester);
      expect(find.text(_withdrawing), findsOneWidget);
      await tester.tap(find.text('撤回同意'));
      await tester.pumpAndSettle();
      expect(engine.withdrawals, 1);
      expect(said, isEmpty);
    });
  });
}
