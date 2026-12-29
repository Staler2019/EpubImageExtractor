import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// How much of each pixel some loops cover (0 to 255), row by row, in the box
/// around them.
class LassoFill {
  const LassoFill({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.coverage,
  });

  final int left;
  final int top;
  final int width;
  final int height;
  final Uint8List coverage;
}

/// Lines looked at per pixel row.
const _linesPerRow = 4;

/// Fills [loops], in pixels, on a [width] x [height] picture. Parts drawn over
/// each other stay filled; a loop inside another one that goes the other way
/// round is a hole. Null when nothing of them is on the picture.
LassoFill? rasterizeLasso(List<List<Offset>> loops, int width, int height) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final p in loops.expand((l) => l)) {
    minX = math.min(minX, p.dx);
    maxX = math.max(maxX, p.dx);
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }

  final left = math.max(0, minX.floor());
  final top = math.max(0, minY.floor());
  final w = math.min(width, maxX.ceil()) - left;
  final h = math.min(height, maxY.ceil()) - top;
  if (w <= 0 || h <= 0) return null;

  final sums = Float32List(w * h);
  _scan(loops, top.toDouble(), 1 / _linesPerRow, h * _linesPerRow, (
    line,
    a,
    b,
  ) {
    final from = math.max(0.0, a - left);
    final to = math.min(w.toDouble(), b - left);
    if (to <= from) return;
    final row = line ~/ _linesPerRow * w;
    final first = from.floor();
    final last = math.min(to.floor(), w - 1);
    if (first == last) {
      sums[row + first] += to - from;
      return;
    }
    sums[row + first] += first + 1 - from;
    for (var x = first + 1; x < last; x++) {
      sums[row + x] += 1;
    }
    sums[row + last] += to - last;
  });
  final coverage = Uint8List(w * h);
  for (var i = 0; i < coverage.length; i++) {
    coverage[i] = (sums[i] * 255 / _linesPerRow).round();
  }
  return LassoFill(
    left: left,
    top: top,
    width: w,
    height: h,
    coverage: coverage,
  );
}

/// The pixels of a [width] x [height] picture whose middle is inside [loops],
/// filled as [rasterizeLasso] does, as ones.
Uint8List lassoPixels(List<List<Offset>> loops, int width, int height) {
  final out = Uint8List(width * height);
  _scan(loops, 0, 1, height, (row, from, to) {
    final first = math.max(0, (from - 0.5).ceil());
    final end = math.min(width, (to - 0.5).ceil());
    if (first < end) out.fillRange(row * width + first, row * width + end, 1);
  });
  return out;
}

/// Whether [point] is inside [loops], filled as [rasterizeLasso] does.
bool lassoContains(List<List<Offset>> loops, Offset point) {
  var inside = false;
  _scan(loops, point.dy - 0.5, 1, 1, (_, from, to) {
    if (from <= point.dx && point.dx <= to) inside = true;
  });
  return inside;
}

/// A place inside [loops], also when they are bent: the middle of a stretch
/// about as wide as the widest one, as near to half their height as there is.
Offset lassoAnchor(List<List<Offset>> loops) {
  const lines = 64;
  final ys = loops.expand((l) => l).map((p) => p.dy);
  final top = ys.reduce(math.min);
  final height = ys.reduce(math.max) - top;
  final step = height / lines;
  final stretches = <({double width, Offset middle})>[];
  if (step > 0) {
    _scan(loops, top, step, lines, (line, from, to) {
      final middle = Offset((from + to) / 2, top + (line + 0.5) * step);
      stretches.add((width: to - from, middle: middle));
    });
  }
  if (stretches.isEmpty) return loops.first.first;
  final widest = stretches.map((s) => s.width).reduce(math.max);
  double away(Offset p) => (p.dy - top - height / 2).abs();
  return stretches
      .where((s) => s.width >= 0.9 * widest)
      .map((s) => s.middle)
      .reduce((a, b) => away(b) < away(a) ? b : a);
}

/// Whether [drawn], in pixels on screen, goes round something: its ends are
/// near each other, and it is not one line drawn to and fro.
bool isLoop(List<Offset> drawn) {
  if (drawn.length < 3) return false;
  var length = 0.0;
  for (var i = 1; i < drawn.length; i++) {
    length += (drawn[i] - drawn[i - 1]).distance;
  }
  final gap = (drawn.last - drawn.first).distance;
  if (length == 0 || gap > 0.5 * length) return false;

  final ys = drawn.map((p) => p.dy);
  final top = ys.reduce(math.min);
  final height = ys.reduce(math.max) - top;
  if (height == 0) return false;
  final lines = (height * _linesPerRow).ceil();
  final step = height / lines;
  var area = 0.0;
  _scan([drawn], top, step, lines, (_, from, to) => area += (to - from) * step);
  final meanWidth = 2 * area / (length + gap);
  return meanWidth >= 1;
}

/// Calls [span] for each stretch inside [loops] on each of [lines] horizontal
/// lines, [step] apart from half a step below [top].
void _scan(
  List<List<Offset>> loops,
  double top,
  double step,
  int lines,
  void Function(int line, double from, double to) span,
) {
  final crossings = List<List<({double x, int turn})>?>.filled(lines, null);
  int firstLine(double y) =>
      ((y - top) / step - 0.5).ceil().clamp(0, lines).toInt();
  for (final loop in loops) {
    for (var i = 0; i < loop.length; i++) {
      final a = loop[i];
      final b = loop[(i + 1) % loop.length];
      if (a.dy == b.dy) continue;
      final down = a.dy < b.dy;
      final (upper, lower) = down ? (a, b) : (b, a);
      final slope = (lower.dx - upper.dx) / (lower.dy - upper.dy);
      final end = firstLine(lower.dy);
      for (var line = firstLine(upper.dy); line < end; line++) {
        final y = top + (line + 0.5) * step;
        (crossings[line] ??= []).add((
          x: upper.dx + (y - upper.dy) * slope,
          turn: down ? 1 : -1,
        ));
      }
    }
  }
  for (var line = 0; line < lines; line++) {
    final all = crossings[line];
    if (all == null) continue;
    all.sort((a, b) => a.x.compareTo(b.x));
    var winding = 0;
    var from = 0.0;
    for (final (:x, :turn) in all) {
      if (winding == 0) from = x;
      winding += turn;
      if (winding == 0) span(line, from, x);
    }
  }
}
