import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/lasso_fill.dart';
import 'package:epud_image_extractor/utils/lasso_snap.dart';

/// Snaps hand-marked loops on real book pages and compares with the prototype
/// the algorithm was chosen with. The pages are copyrighted, so they stay out
/// of the repository: `LASSO_PROBE=<folder> flutter test test/measure`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final folder = Platform.environment['LASSO_PROBE'];

  test(
    'snaps as well as the prototype',
    () async {
      final pictures = <String, ({Uint8List rgba, int w, int h})>{};
      Future<({Uint8List rgba, int w, int h})> load(String name) async {
        final file = await File('$folder/$name').readAsBytes();
        final codec = await ui.instantiateImageCodec(file);
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData())!;
        return (
          rgba: data.buffer.asUint8List(),
          w: image.width,
          h: image.height,
        );
      }

      final cells = <String, Map<String, List<double>>>{};
      final cases = jsonDecode(File('$folder/cases.json').readAsStringSync());
      for (final c in cases as List) {
        final name = c['image'] as String;
        final (:rgba, :w, :h) = pictures[name] ??= await load(name);
        // The prototype counts from the pixels' middles.
        List<ui.Offset> loop(String key) => [
          for (final [num x, num y] in c[key] as List)
            ui.Offset(x + 0.5, y + 0.5),
        ];
        final band = (c['band'] as num).toDouble();
        final snapped = snapLassoToEdges(rgba, w, h, loop('line'), band: band);
        cells
            .putIfAbsent('${c['set']} ${c['err']} ${c['band']}', () => {})
            .putIfAbsent(c['region'] as String, () => [])
            .add(_iou(snapped, loop('truth'), w, h));
      }

      final expected = {
        for (final m in RegExp(
          r'^(\w+ \d+ \d+) .*snapped ([\d.]+)/',
          multiLine: true,
        ).allMatches(File('$folder/result.txt').readAsStringSync()))
          m[1]!: double.parse(m[2]!),
      };
      expect(cells.keys, unorderedEquals(expected.keys));
      double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
      final got = cells.map((k, v) => MapEntry(k, mean(v.values.map(mean))));
      for (final k in got.keys) {
        debugPrint('$k: ${got[k]!.toStringAsFixed(3)}, was ${expected[k]}');
      }
      for (final k in got.keys) {
        expect(got[k], greaterThan(expected[k]! - 0.03), reason: k);
      }
    },
    skip: folder == null ? 'LASSO_PROBE names no folder' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

double _iou(List<ui.Offset> a, List<ui.Offset> b, int w, int h) {
  Uint8List mask(List<ui.Offset> loop) {
    final out = Uint8List(w * h);
    final f = rasterizeLasso([loop], w, h);
    if (f == null) return out;
    for (var i = 0; i < f.coverage.length; i++) {
      if (f.coverage[i] < 128) continue;
      out[(f.top + i ~/ f.width) * w + f.left + i % f.width] = 1;
    }
    return out;
  }

  final p = mask(a), q = mask(b);
  var both = 0, any = 0;
  for (var i = 0; i < p.length; i++) {
    both += p[i] & q[i];
    any += p[i] | q[i];
  }
  return both / any;
}
