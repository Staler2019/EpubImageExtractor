import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/widgets/cutout_panel.dart';

void main() {
  // The test font is wider than Roboto: labels would wrap where they do not.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium']) {
      final file = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(file)));
    }
    await roboto.load();
  });

  late List<String> log;
  setUp(() => log = []);

  Future<void> pump(
    WidgetTester tester, {
    double width = 390,
    double minHeight = 0,
    double bottomInset = 0,
    bool analysing = false,
    bool canUndo = true,
    bool canRedo = true,
    bool canInvert = true,
    bool canSave = true,
    bool about = false,
    PointMode mode = PointMode.include,
    double area = 60,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: bottomInset);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CutoutPanel(
              analysing: analysing,
              mode: mode,
              area: area,
              minHeight: minHeight,
              onMode: (m) => log.add(m.name),
              onArea: (v) => log.add('area'),
              onAreaEnd: (v) => log.add('end'),
              onAbout: about ? () => log.add('about') : null,
              onUndo: canUndo ? () => log.add('undo') : null,
              onRedo: canRedo ? () => log.add('redo') : null,
              onInvert: canInvert ? () => log.add('invert') : null,
              onClose: () => log.add('close'),
              onSave: canSave ? () => log.add('save') : null,
            ),
          ),
        ),
      ),
    );
  }

  double height(WidgetTester t) => t.getSize(find.byType(CutoutPanel)).height;
  double dy(WidgetTester t, Finder f) => t.getCenter(f).dy;

  testWidgets('(a) on a phone: mode and undo, area, then the actions', (
    tester,
  ) async {
    await pump(tester);
    expect(height(tester), 200);
    const top = 844 - 200;
    expect(dy(tester, find.text('Include')), top + 36);
    expect(dy(tester, find.byTooltip('Undo')), top + 36);
    expect(dy(tester, find.byTooltip('Redo')), top + 36);
    expect(dy(tester, find.byType(Slider)), top + 90);
    expect(dy(tester, find.byTooltip('Close')), top + 160);
    expect(dy(tester, find.text('Save')), top + 160);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('(b) from 648 px the controls share one row', (tester) async {
    await pump(tester, width: 648);
    expect(height(tester), 128);
    const row = 844 - 128 + 24.0;
    expect(dy(tester, find.text('Include')), row);
    expect(dy(tester, find.byType(Slider)), row);
    expect(dy(tester, find.byTooltip('Undo')), row);
    await pump(tester, width: 647);
    expect(height(tester), 200);
  });

  testWidgets(
    '(i) About stands right of Close, where there is something to tell',
    (tester) async {
      final about = find.byTooltip('About cutout');
      await pump(tester);
      expect(about, findsNothing);
      for (final width in [390.0, 800.0]) {
        await pump(tester, width: width, about: true);
        expect(dy(tester, about), dy(tester, find.byTooltip('Close')));
        expect(
          tester.getCenter(about).dx -
              tester.getCenter(find.byTooltip('Close')).dx,
          48,
        );
        await tester.tap(about);
      }
      expect(log, ['about', 'about']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '(l) Redo stands right of Undo, off while there is nothing to redo',
    (tester) async {
      for (final width in [390.0, 800.0]) {
        await pump(tester, width: width);
        expect(
          tester.getCenter(find.byTooltip('Redo')) -
              tester.getCenter(find.byTooltip('Undo')),
          const Offset(48, 0),
        );
      }
      await tester.tap(find.byTooltip('Redo'));
      expect(log, ['redo']);
      await pump(tester, canRedo: false);
      await tester.tap(find.byTooltip('Redo'), warnIfMissed: false);
      expect(log, ['redo']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('(m) Invert stands right of Area, off while it cannot be done', (
    tester,
  ) async {
    final invert = find.byTooltip('Invert');
    await pump(tester);
    expect(dy(tester, invert), dy(tester, find.byType(Slider)));
    expect(tester.getCenter(invert).dx, 390 - 8 - 24);
    await pump(tester, width: 800);
    expect(
      tester.getCenter(find.byTooltip('Undo')) - tester.getCenter(invert),
      const Offset(48, 0),
    );
    await tester.tap(invert);
    expect(log, ['invert']);
    await pump(tester, canInvert: false);
    await tester.tap(invert, warnIfMissed: false);
    expect(log, ['invert']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('(j) About works while the object is looked for', (tester) async {
    await pump(tester, about: true, analysing: true);
    await tester.tap(find.byTooltip('About cutout'));
    expect(log, ['about']);
  });

  testWidgets('(k) fits the narrowest phone with About', (tester) async {
    await pump(tester, width: 320, about: true);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byTooltip('Redo')).right,
      lessThanOrEqualTo(320),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('(c) covers the bars below: at least minHeight, actions last', (
    tester,
  ) async {
    await pump(tester, width: 800, minHeight: 200);
    expect(height(tester), 200);
    expect(dy(tester, find.byTooltip('Close')), 844 - 40);
  });

  testWidgets('(d) keeps clear of the system bar', (tester) async {
    await pump(tester, bottomInset: 24);
    expect(height(tester), 224);
    expect(dy(tester, find.byTooltip('Close')), 844 - 24 - 40);
  });

  testWidgets('(e) every control reports', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Exclude'));
    await tester.tap(find.byTooltip('Undo'));
    await tester.tap(find.byTooltip('Close'));
    await tester.tap(find.text('Save'));
    expect(log, ['exclude', 'undo', 'close', 'save']);
    log.clear();
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    expect(log.first, 'area');
    expect(log.last, 'end');
    expect(log.where((e) => e == 'end').length, 1);
  });

  testWidgets('(f) while analysing only Close works', (tester) async {
    await pump(tester, analysing: true);
    await tester.tap(find.text('Exclude'), warnIfMissed: false);
    await tester.tap(find.byTooltip('Undo'), warnIfMissed: false);
    await tester.tap(find.byTooltip('Redo'), warnIfMissed: false);
    await tester.tap(find.byTooltip('Invert'), warnIfMissed: false);
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    expect(log, isEmpty);
    await tester.tap(find.byTooltip('Close'));
    expect(log, ['close']);
  });

  testWidgets('(g) shows the mode and the area it is given', (tester) async {
    await pump(tester, mode: PointMode.exclude, area: 42);
    final modes = tester.widget<SegmentedButton<PointMode>>(
      find.byType(SegmentedButton<PointMode>),
    );
    expect(modes.selected, {PointMode.exclude});
    expect(modes.showSelectedIcon, isFalse);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect((slider.min, slider.value, slider.max), (1, 42, 100));
  });

  testWidgets('(h) large text does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, width: 360);
    expect(tester.takeException(), isNull);
  });
}
