import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Pixels around a loop, beyond the band searched, that its edges depend on.
const int lassoSnapMargin = 9;

/// Moves [loop], in pixels of a [width] x [height] RGBA picture, onto the edges
/// near it: at most [band] pixels away, and where there is no edge it stays.
///
/// The band along the loop is laid out flat, one row per pixel of its length;
/// the cheapest way through it, round and back to where it began, is the
/// result. Measured on hand-marked book pages: see the ledger of feat/cutout-lasso.
List<Offset> snapLassoToEdges(
  Uint8List rgba,
  int width,
  int height,
  List<Offset> loop, {
  required double band,
}) {
  final line = _resample(loop);
  final normals = _normals(line);
  final edges = _edges(rgba, width, height);

  const step = 0.5;
  final reach = (band / step).floor();
  final across = 2 * reach + 1;
  final n = line.length;
  final cost = Float32List(n * across);
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < across; k++) {
      final offset = (k - reach) * step;
      final p = line[i] + normals[i] * offset;
      final away = offset / band;
      cost[i * across + k] =
          1 - _sample(edges, width, height, p) + 0.6 * away * away;
    }
  }
  final path = _cheapestRound(cost, n, across);
  return [
    for (var i = 0; i < n; i++)
      line[i] + normals[i] * ((path[i] - reach) * step),
  ];
}

/// For each of [n] rows, the column of the cheapest closed way through [cost]:
/// neighbouring rows at most two columns apart. It goes round twice and takes
/// the middle, so that the start does not matter.
Int32List _cheapestRound(Float32List cost, int n, int across) {
  const maxStep = 2;
  const stepCost = 0.175;
  var before = Float64List.fromList(cost.sublist(0, across));
  var now = Float64List(across);
  final cameFrom = Int8List(2 * n * across);
  for (var i = 1; i < 2 * n; i++) {
    final row = i % n * across;
    for (var k = 0; k < across; k++) {
      var best = double.infinity;
      var move = 0;
      for (var s = -maxStep; s <= maxStep; s++) {
        final j = k - s;
        if (j < 0 || j >= across) continue;
        final c = before[j] + stepCost * s.abs();
        if (c < best) {
          best = c;
          move = s;
        }
      }
      now[k] = best + cost[row + k];
      cameFrom[i * across + k] = move;
    }
    (before, now) = (now, before);
  }
  var k = 0;
  for (var j = 1; j < across; j++) {
    if (before[j] < before[k]) k = j;
  }
  final path = Int32List(n);
  final first = n ~/ 2;
  for (var i = 2 * n - 1; i >= first; i--) {
    if (i < first + n) path[i % n] = k;
    k -= cameFrom[i * across + k];
  }
  return path;
}

/// [loop] closed, with a point about every pixel.
List<Offset> _resample(List<Offset> loop) {
  final ends = [...loop, loop.first];
  final at = Float64List(ends.length);
  for (var i = 1; i < ends.length; i++) {
    at[i] = at[i - 1] + (ends[i] - ends[i - 1]).distance;
  }
  final n = math.max(16, at.last.floor());
  final out = <Offset>[];
  var i = 1;
  for (var j = 0; j < n; j++) {
    final s = j * at.last / n;
    while (i < ends.length - 1 && at[i] < s) {
      i++;
    }
    final span = at[i] - at[i - 1];
    final t = span > 0 ? (s - at[i - 1]) / span : 0.0;
    out.add(ends[i - 1] + (ends[i] - ends[i - 1]) * t);
  }
  return out;
}

/// The direction across the closed [line] at each of its points.
List<Offset> _normals(List<Offset> line) {
  const near = 4;
  final n = line.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        final t = line[(i + near) % n] - line[(i - near) % n];
        return Offset(t.dy, -t.dx) / (t.distance + 1e-6);
      }(),
  ];
}

/// [values] at [p], between the pixels' middles; the border goes on outside.
double _sample(Float32List values, int width, int height, Offset p) {
  final x = (p.dx - 0.5).clamp(0.0, width - 1.0);
  final y = (p.dy - 0.5).clamp(0.0, height - 1.0);
  final x0 = x.floor();
  final y0 = y.floor();
  final x1 = math.min(x0 + 1, width - 1);
  final y1 = math.min(y0 + 1, height - 1);
  final fx = x - x0;
  final top = values[y0 * width + x0] * (1 - fx) + values[y0 * width + x1] * fx;
  final low = values[y1 * width + x0] * (1 - fx) + values[y1 * width + x1] * fx;
  return top + (low - top) * (y - y0);
}

/// How surely each pixel is on an edge, 0 to 1: a dark line at most 8 px wide,
/// or, for less, a change of colour.
Float32List _edges(Uint8List rgba, int width, int height) {
  final n = width * height;
  final gray = Uint8List(n);
  final l = Float32List(n);
  final a = Float32List(n);
  final b = Float32List(n);
  for (var i = 0, p = 0; i < n; i++, p += 4) {
    final red = rgba[p], green = rgba[p + 1], blue = rgba[p + 2];
    gray[i] = (0.299 * red + 0.587 * green + 0.114 * blue).round();
    final r = _linear[red], g = _linear[green], u = _linear[blue];
    // sRGB to CIE Lab under D65.
    final x = _labCurve((0.412453 * r + 0.35758 * g + 0.180423 * u) / 0.950456);
    final y = _labCurve(0.212671 * r + 0.71516 * g + 0.072169 * u);
    final z = _labCurve(
      (0.019334 * r + 0.119193 * g + 0.950227 * u) / 1.088754,
    );
    l[i] = 116 * y - 16;
    a[i] = 500 * (x - y);
    b[i] = 200 * (y - z);
  }
  final closed = _slide(
    _slide(gray, width, height, math.max),
    width,
    height,
    math.min,
  );
  final change = Float32List(n);
  for (final channel in [l, a, b]) {
    _addGradient(change, _blur(channel, width, height), width, height);
  }
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final line = math.min(1.0, (closed[i] - gray[i]) / 60);
    final colour = math.min(1.0, math.sqrt(change[i]) / 4 / 20);
    out[i] = math.max(line, 0.6 * colour);
  }
  return out;
}

final Float64List _linear = Float64List.fromList([
  for (var v = 0; v < 256; v++)
    v / 255 <= 0.04045
        ? v / 255 / 12.92
        : math.pow((v / 255 + 0.055) / 1.055, 2.4).toDouble(),
]);

double _labCurve(double t) =>
    t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;

/// The [pick] of the 9 x 9 pixels around each one.
Uint8List _slide(
  Uint8List values,
  int width,
  int height,
  int Function(int, int) pick,
) {
  const reach = 4;
  final rows = Uint8List(values.length);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    for (var x = 0; x < width; x++) {
      var v = values[row + x];
      final end = math.min(width - 1, x + reach);
      for (var j = math.max(0, x - reach); j <= end; j++) {
        v = pick(v, values[row + j]);
      }
      rows[row + x] = v;
    }
  }
  final out = Uint8List(values.length);
  for (var y = 0; y < height; y++) {
    final from = math.max(0, y - reach);
    final end = math.min(height - 1, y + reach);
    for (var x = 0; x < width; x++) {
      var v = rows[y * width + x];
      for (var j = from; j <= end; j++) {
        v = pick(v, rows[j * width + x]);
      }
      out[y * width + x] = v;
    }
  }
  return out;
}

/// [i] mirrored at the ends of a row of [n].
int _mirror(int i, int n) {
  if (n == 1) return 0;
  final period = 2 * (n - 1);
  final m = i.abs() % period;
  return m < n ? m : period - m;
}

/// A Gaussian blur of one pixel.
Float32List _blur(Float32List values, int width, int height) {
  const reach = 4;
  final weights = [for (var d = -reach; d <= reach; d++) math.exp(-d * d / 2)];
  final sum = weights.reduce((p, q) => p + q);
  final rows = Float32List(values.length);
  final out = Float32List(values.length);
  for (var k = 0; k <= 2 * reach; k++) {
    final weight = weights[k] / sum;
    for (var x = 0; x < width; x++) {
      final j = _mirror(x + k - reach, width);
      for (var row = 0; row < values.length; row += width) {
        rows[row + x] += values[row + j] * weight;
      }
    }
  }
  for (var k = 0; k <= 2 * reach; k++) {
    final weight = weights[k] / sum;
    for (var y = 0; y < height; y++) {
      final from = _mirror(y + k - reach, height) * width;
      final row = y * width;
      for (var x = 0; x < width; x++) {
        out[row + x] += rows[from + x] * weight;
      }
    }
  }
  return out;
}

/// Adds the squared Sobel gradient of [v] to [sum].
void _addGradient(Float32List sum, Float32List v, int width, int height) {
  for (var y = 0; y < height; y++) {
    final up = _mirror(y - 1, height) * width;
    final row = y * width;
    final down = _mirror(y + 1, height) * width;
    for (var x = 0; x < width; x++) {
      final l = _mirror(x - 1, width);
      final r = _mirror(x + 1, width);
      final dx =
          v[up + r] -
          v[up + l] +
          2 * (v[row + r] - v[row + l]) +
          v[down + r] -
          v[down + l];
      final dy =
          v[down + l] -
          v[up + l] +
          2 * (v[down + x] - v[up + x]) +
          v[down + r] -
          v[up + r];
      sum[row + x] += dx * dx + dy * dy;
    }
  }
}
