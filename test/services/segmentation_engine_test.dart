import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/segmentation_consent.dart';
import 'package:epud_image_extractor/services/segmentation_engine.dart';

const _channel = MethodChannel(
  'com.staler2019.epud_image_extractor/segmentation',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  void answer(FutureOr<Object?> Function(MethodCall call) reply) {
    calls = [];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  SegmentationEngine mac() =>
      SegmentationEngine.forPlatform(TargetPlatform.macOS);

  group('forPlatform', () {
    test('(a) macOS gets the channel engine with the Apple cuts', () {
      final engine = mac();
      expect(engine, isA<MethodChannelSegmentationEngine>());
      expect(engine.traits.firstCut, 0.4);
      expect(engine.traits.addTapCut, 0.4);
      expect(engine.traits.halfWidth, 0.15);
    });

    test('(u) Android gets the engine that asks, with its cuts', () {
      final engine = SegmentationEngine.forPlatform(TargetPlatform.android);
      expect(engine, isA<ConsentingSegmentationEngine>());
      expect(engine.traits, same(EngineTraits.mediaPipe));
      expect(mac(), isNot(isA<ConsentingSegmentationEngine>()));
    });

    test('(b) every other platform is unsupported', () async {
      for (final p in TargetPlatform.values) {
        if (p == TargetPlatform.macOS || p == TargetPlatform.android) continue;
        final engine = SegmentationEngine.forPlatform(p);
        expect(engine, isA<UnsupportedSegmentationEngine>(), reason: '$p');
        expect(await engine.isSupported(), isFalse, reason: '$p');
      }
    });
  });

  group('isSupported', () {
    test('(c) passes on the native answer and asks once', () async {
      answer((_) => true);
      final engine = mac();
      expect(await engine.isSupported(), isTrue);
      expect(await engine.isSupported(), isTrue);
      expect(calls.map((c) => c.method), ['isSupported']);
    });

    test('(d) false, null and a native error are all unsupported', () async {
      answer((_) => false);
      expect(await mac().isSupported(), isFalse);
      answer((_) => null);
      expect(await mac().isSupported(), isFalse);
      answer((_) => throw PlatformException(code: 'x'));
      expect(await mac().isSupported(), isFalse);
    });

    test('(e) no native handler is unsupported', () async {
      expect(await mac().isSupported(), isFalse);
    });
  });

  group('calls', () {
    test('(f) load sends the pixels with their size', () async {
      answer((_) => null);
      final rgba = Uint8List(2 * 3 * 4);
      await mac().load(rgba, 2, 3);
      expect(calls.single.method, 'load');
      expect(calls.single.arguments, {'rgba': rgba, 'width': 2, 'height': 3});
    });

    test('(g) segment sends the points and returns the mask', () async {
      answer(
        (_) => {
          'width': 2,
          'height': 1,
          'mask': Uint8List.fromList([7, 9]),
        },
      );
      final mask = await mac().segment(const [
        SelectionPoint.include(0.25, 0.5),
        SelectionPoint.exclude(1, 0),
      ]);
      expect(calls.single.arguments, {
        'points': [
          {'x': 0.25, 'y': 0.5, 'include': true},
          {'x': 1.0, 'y': 0.0, 'include': false},
        ],
      });
      expect([mask!.width, mask.height, ...mask.values], [2, 1, 7, 9]);
    });

    test('(h) a null answer means nothing was found', () async {
      answer((_) => null);
      expect(await mac().segment(const [SelectionPoint.include(0, 0)]), isNull);
    });

    test('(i) an answer that is not a whole mask is an error', () async {
      for (final bad in <Map<String, Object?>>[
        {'width': 2, 'height': 2, 'mask': Uint8List(3)},
        {'width': 2, 'mask': Uint8List(2)},
      ]) {
        answer((_) => bad);
        await expectLater(
          mac().segment(const [SelectionPoint.include(0, 0)]),
          throwsA(isA<PlatformException>()),
        );
      }
    });

    test('(j) release does not throw, whatever the native side does', () async {
      answer((_) => throw PlatformException(code: 'x'));
      await mac().release();
      expect(calls.single.method, 'release');
      messenger.setMockMethodCallHandler(_channel, null);
      await mac().release();
    });

    test('(k) the unsupported engine refuses work', () async {
      const engine = UnsupportedSegmentationEngine();
      expect(() => engine.load(Uint8List(4), 1, 1), throwsUnsupportedError);
      expect(() => engine.segment(const []), throwsUnsupportedError);
      await engine.release();
    });
  });

  group('consent', () {
    SegmentationEngine asking() =>
        ConsentingSegmentationEngine(EngineTraits.mediaPipe);

    test('(l) the MediaPipe cuts', () {
      const t = EngineTraits.mediaPipe;
      expect([t.firstCut, t.addTapCut, t.halfWidth], [0.18, 0.5, 0.1]);
    });

    test('(m) the Mac needs none and is never asked for it', () async {
      answer((_) => 'needed');
      final engine = mac();
      expect(await engine.consent(), SegmentationConsent.notNeeded);
      expect(await engine.grantConsent(), isTrue);
      expect(await engine.withdrawConsent(), (saved: true, ended: true));
      expect(await engine.openPrivacyPage(), isFalse);
      expect(calls, isEmpty);
    });

    test('(n) passes on the native state, afresh each time', () async {
      final answers = ['needed', 'given', 'withdrawalUnsaved', 'notNeeded'];
      answer((_) => answers.removeAt(0));
      final engine = asking();
      expect(await engine.consent(), SegmentationConsent.needed);
      expect(await engine.consent(), SegmentationConsent.given);
      expect(await engine.consent(), SegmentationConsent.withdrawalUnsaved);
      expect(await engine.consent(), SegmentationConsent.notNeeded);
      expect(calls.map((c) => c.method).toSet(), {'consent'});
    });

    test('(o) without a clear answer consent is needed', () async {
      for (final bad in <Object?>[null, 'yes']) {
        answer((_) => bad);
        expect(await asking().consent(), SegmentationConsent.needed);
      }
      answer((_) => throw PlatformException(code: 'x'));
      expect(await asking().consent(), SegmentationConsent.needed);
    });

    test('(p) without a native side none is needed', () async {
      expect(await asking().consent(), SegmentationConsent.notNeeded);
    });

    test('(q) granting tells whether it was saved', () async {
      answer((_) => true);
      expect(await asking().grantConsent(), isTrue);
      expect(calls.single.method, 'grantConsent');
      answer((_) => false);
      expect(await asking().grantConsent(), isFalse);
      answer((_) => null);
      expect(await asking().grantConsent(), isFalse);
      answer((_) => throw PlatformException(code: 'x'));
      expect(await asking().grantConsent(), isFalse);
    });

    test('(r) withdrawing tells what worked', () async {
      answer((_) => {'saved': true, 'ended': false});
      expect(await asking().withdrawConsent(), (saved: true, ended: false));
      expect(calls.single.method, 'withdrawConsent');
      answer((_) => {'saved': false, 'ended': true});
      expect(await asking().withdrawConsent(), (saved: false, ended: true));
    });

    test('(s) a withdrawal without an answer did not work', () async {
      const failed = (saved: false, ended: false);
      answer((_) => null);
      expect(await asking().withdrawConsent(), failed);
      answer((_) => throw PlatformException(code: 'x'));
      expect(await asking().withdrawConsent(), failed);
    });

    test('(t) the privacy page tells whether it opened', () async {
      answer((_) => true);
      expect(await asking().openPrivacyPage(), isTrue);
      expect(calls.single.method, 'openPrivacyPage');
      answer((_) => throw PlatformException(code: 'x'));
      expect(await asking().openPrivacyPage(), isFalse);
    });
  });
}
