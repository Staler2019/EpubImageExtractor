import 'package:epud_image_extractor/utils/responsive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<int> columnsAt(WidgetTester tester, double width) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    late int columns;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            columns = Responsive.gridColumns(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return columns;
  }

  testWidgets('gridColumns is 3 on phone', (tester) async {
    expect(await columnsAt(tester, 390), 3);
  });

  testWidgets('gridColumns is 4 on tablet', (tester) async {
    expect(await columnsAt(tester, 800), 4);
  });

  testWidgets('gridColumns is 5 on desktop', (tester) async {
    expect(await columnsAt(tester, 1280), 5);
  });
}
