import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/gallery_zoom.dart';
import 'package:epud_image_extractor/utils/responsive.dart';

void main() {
  group('gallery_zoom', () {
    testWidgets('(a) the level tables per screen class', (tester) async {
      expect(galleryColumnLevels(DeviceFormFactor.phone), [3, 4, 7]);
      expect(galleryColumnLevels(DeviceFormFactor.tablet), [4, 5, 9]);
      expect(galleryColumnLevels(DeviceFormFactor.desktop), [5, 7, 12]);
      expect(phoneColumnLevels, [3, 4, 7]);
      expect(galleryZoomLevelCount, 3);

      const widths = {
        DeviceFormFactor.phone: 390.0,
        DeviceFormFactor.tablet: 800.0,
        DeviceFormFactor.desktop: 1280.0,
      };
      for (final entry in widths.entries) {
        late int columns;
        late DeviceFormFactor factor;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: Size(entry.value, 800)),
            child: Builder(
              builder: (context) {
                columns = Responsive.gridColumns(context);
                factor = Responsive.of(context);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(factor, entry.key);
        expect(galleryColumnLevels(entry.key)[0], columns);
      }
    });

    test('(b) snapZoomLevel picks the nearest column count', () {
      expect(snapZoomLevel([3, 4, 7], 3, 1.0), 0);
      expect(snapZoomLevel([3, 4, 7], 3, 0.78), 1);
      expect(snapZoomLevel([3, 4, 7], 3, 0.6), 1);
      expect(snapZoomLevel([3, 4, 7], 3, 0.45), 2);
      expect(snapZoomLevel([3, 4, 7], 7, 1.5), 1);
      expect(snapZoomLevel([3, 4, 7], 4, 2.0), 0);
    });

    test('(b) tie goes to the lower index', () {
      expect(snapZoomLevel([3, 4, 7], 4, 4 / 5.5), 1);
    });

    test('(c) pinchScaleBounds spans the first to the last level', () {
      final a = pinchScaleBounds([3, 4, 7], 3);
      expect(a.min, closeTo(3 / 7, 1e-9));
      expect(a.max, closeTo(1, 1e-9));
      final b = pinchScaleBounds([3, 4, 7], 7);
      expect(b.min, closeTo(1, 1e-9));
      expect(b.max, closeTo(7 / 3, 1e-9));
    });

    test('(d) GridSlots.cellRect includes the spacing and the offset', () {
      const slots = GridSlots(columns: 3, cellSize: 100, scrollOffset: 50);
      expect(slots.spacing, 2);
      expect(slots.cellRect(4), const Rect.fromLTWH(102, 52, 100, 100));
      expect(slots.rowTop(4), 52);
    });

    test('(e) pinchedRect scales about the focal', () {
      expect(
        pinchedRect(
          const Rect.fromLTWH(100, 100, 100, 100),
          const Offset(100, 100),
          0.5,
        ),
        const Rect.fromLTWH(100, 100, 50, 50),
      );
    });

    test('(e) anchoredScrollOffset keeps the anchor row top', () {
      const from = GridSlots(columns: 3, cellSize: 100, scrollOffset: 400);
      const focal = Offset(150, 300);
      final target = pinchedRect(from.cellRect(13), focal, 0.78).top;
      final rowTopNew = (13 ~/ 4) * (74 + 2);
      final offset = anchoredScrollOffset(
        from: from,
        columns: 4,
        cellSize: 74,
        anchor: 13,
        focal: focal,
        scale: 0.78,
        itemCount: 60,
        viewportHeight: 700,
      );
      expect(offset, closeTo(rowTopNew - target, 1e-9));
      expect(offset, greaterThan(0));
    });

    test('(e) anchoredScrollOffset is clamped to 0', () {
      const from = GridSlots(columns: 3, cellSize: 100, scrollOffset: 0);
      const focal = Offset(150, 300);
      final target = pinchedRect(from.cellRect(1), focal, 0.78).top;
      // Unclamped this would be negative: the anchor's new row top is 0.
      expect(0 - target, lessThan(0));
      expect(
        anchoredScrollOffset(
          from: from,
          columns: 4,
          cellSize: 74,
          anchor: 1,
          focal: focal,
          scale: 0.78,
          itemCount: 60,
          viewportHeight: 700,
        ),
        0,
      );
    });

    test('(e) anchoredScrollOffset is clamped to the content end', () {
      const from = GridSlots(columns: 3, cellSize: 100, scrollOffset: 1500);
      const focal = Offset(0, 700);
      final target = pinchedRect(from.cellRect(59), focal, 0.78).top;
      // 60 items at 4 columns: 15 rows of 74 with 14 gaps of 2 = 1138.
      // Unclamped the offset would pass the content end, 1138 - 700.
      expect(14 * 76 - target, greaterThan(1138 - 700));
      final offset = anchoredScrollOffset(
        from: from,
        columns: 4,
        cellSize: 74,
        anchor: 59,
        focal: focal,
        scale: 0.78,
        itemCount: 60,
        viewportHeight: 700,
      );
      expect(offset, closeTo(1138 - 700, 1e-9));
    });

    test('(f) cellIndexAt finds the cell under a point', () {
      const slots = GridSlots(columns: 3, cellSize: 100, scrollOffset: 50);
      // Cell 7: row 2, col 1 → x 102..202, y 204 - 50 = 154..254.
      expect(cellIndexAt(slots, const Offset(150, 200), 60), 7);
      expect(cellIndexAt(slots, const Offset(150, 100000), 60), 59);
    });
  });
}
