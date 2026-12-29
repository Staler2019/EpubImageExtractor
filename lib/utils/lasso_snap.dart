import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Pixels around a place that how surely it is on an edge depends on.
const int _edgeMargin = 9;

/// How many times the band is searched when too little is found in it.
const int _wider = 3;

/// How far from a loop the picture matters to [snapLassoToEdges].
double lassoSnapMargin(double band) => (_wider + 1) * band + _edgeMargin;

/// Moves [loop], in pixels of a [width] x [height] RGBA picture, onto the edges
/// near it: at most [band] pixels away, and where there is no edge it stays.
///
/// A loop drawn too far off meets few edges there. It is moved up to three
/// times as far when that puts most of it on one and does not fold it onto
/// itself; always looking that far draws small things to what lies beside
/// them. Measured on hand-marked book pages: see the ledger of
/// feat/cutout-lasso.
List<Offset> snapLassoToEdges(
  Uint8List rgba,
  int width,
  int height,
  List<Offset> loop, {
  required double band,
}) {
  const enough = 0.6;
  const enoughWider = 0.75;
  const mostFolded = 0.35;
  final line = _resample(loop);
  final normals = _normals(line);
  final edges = _Edges(rgba, width, height);
  (List<Offset>, double) within(double reach) {
    edges.findNear(line, reach);
    final moved = _moved(line, normals, edges, reach);
    return (moved, _edgeShare(moved, edges, border: band));
  }

  final (near, share) = within(band);
  if (share >= enough) return near;
  final (far, farShare) = within(_wider * band);
  if (farShare < enoughWider) return near;
  return _foldedShare(far, normals) <= mostFolded ? far : near;
}

/// The share of [loop] that lies on a part of it from the opposite side, as that
/// of a slim loop does when both its sides are moved onto the same edge; what
/// only shrinks has its own side next to it. [normals] are those of the loop as
/// it was drawn.
double _foldedShare(List<Offset> loop, List<Offset> normals) {
  const cell = 3;
  // The cosine of about 135 degrees.
  const opposite = -0.7;
  (int, int) cellOf(Offset p) => (p.dx ~/ cell, p.dy ~/ cell);
  final places = <(int, int), List<Offset>>{};
  for (final (i, p) in loop.indexed) {
    (places[cellOf(p)] ??= []).add(normals[i]);
  }
  bool isFolded(int i) {
    final (x, y) = cellOf(loop[i]);
    final n = normals[i];
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        for (final m in places[(x + dx, y + dy)] ?? const <Offset>[]) {
          if (n.dx * m.dx + n.dy * m.dy < opposite) return true;
        }
      }
    }
    return false;
  }

  return Iterable<int>.generate(loop.length).where(isFolded).length /
      loop.length;
}

/// The share of [line] that is on one of [edges]. What is less than [border]
/// from the picture's border is left out: it follows that, not an edge.
double _edgeShare(List<Offset> line, _Edges edges, {required double border}) {
  const sure = 0.3;
  final inner = Rect.fromLTWH(
    0,
    0,
    edges.width.toDouble(),
    edges.height.toDouble(),
  ).deflate(border);
  final counted = line.where(inner.contains);
  if (counted.isEmpty) return 1;
  final on = counted.where((p) => edges.at(p) >= sure);
  return on.length / counted.length;
}

/// [line] moved along its [normals] onto [edges], at most [band] pixels away.
///
/// The band along it is laid out flat, one row per pixel of its length; the
/// cheapest way through it, round and back to where it began, is the result.
List<Offset> _moved(
  List<Offset> line,
  List<Offset> normals,
  _Edges edges,
  double band,
) {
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
      cost[i * across + k] = 1 - edges.at(p) + 0.6 * away * away;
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

/// How surely the places of a [width] x [height] RGBA picture are on an edge,
/// found where it is asked for.
class _Edges {
  _Edges(this._rgba, this.width, this.height)
    : _values = Float32List(width * height),
      _columns = (width + _block - 1) ~/ _block,
      _rows = (height + _block - 1) ~/ _block {
    _found = Uint8List(_columns * _rows);
  }

  static const _block = 64;

  final Uint8List _rgba;
  final int width;
  final int height;
  final Float32List _values;
  final int _columns;
  final int _rows;
  late final Uint8List _found;

  /// How sure it is at [p], between the pixels' middles; the border goes on
  /// outside.
  double at(Offset p) {
    final x = (p.dx - 0.5).clamp(0.0, width - 1.0);
    final y = (p.dy - 0.5).clamp(0.0, height - 1.0);
    final x0 = x.floor();
    final y0 = y.floor();
    final x1 = math.min(x0 + 1, width - 1);
    final top = y0 * width;
    final low = math.min(y0 + 1, height - 1) * width;
    final fx = x - x0;
    final above = _values[top + x0] * (1 - fx) + _values[top + x1] * fx;
    final below = _values[low + x0] * (1 - fx) + _values[low + x1] * fx;
    return above + (below - above) * (y - y0);
  }

  /// Finds [lassoEdges] up to [band] from [line]: the picture is worked on in
  /// blocks, and those the line does not come near, or done before, are left
  /// out.
  void findNear(List<Offset> line, double band) {
    final wanted = Uint8List(_columns * _rows);
    int blockAt(double v, int count) =>
        (v / _block).floor().clamp(0, count - 1).toInt();
    // One more, for the pixels a place in between is read from.
    final reach = band + 1;
    for (final p in line) {
      final right = blockAt(p.dx + reach, _columns);
      final low = blockAt(p.dy + reach, _rows);
      for (var y = blockAt(p.dy - reach, _rows); y <= low; y++) {
        for (var x = blockAt(p.dx - reach, _columns); x <= right; x++) {
          wanted[y * _columns + x] = 1 - _found[y * _columns + x];
        }
      }
    }
    for (var y = 0; y < _rows; y++) {
      for (var x = 0; x < _columns; x++) {
        if (wanted[y * _columns + x] == 0) continue;
        final first = x;
        while (x + 1 < _columns && wanted[y * _columns + x + 1] != 0) {
          x++;
        }
        _find(y, first, x);
      }
    }
  }

  /// Finds the edges in the blocks from [first] to [last] of a [row].
  void _find(int row, int first, int last) {
    final top = row * _block;
    final bottom = math.min(height, top + _block);
    final left = first * _block;
    final right = math.min(width, (last + 1) * _block);
    final partTop = math.max(0, top - _edgeMargin);
    final partHeight = math.min(height, bottom + _edgeMargin) - partTop;
    final partLeft = math.max(0, left - _edgeMargin);
    final partWidth = math.min(width, right + _edgeMargin) - partLeft;
    final part = Uint8List(partWidth * partHeight * 4);
    for (var y = 0; y < partHeight; y++) {
      final to = y * partWidth * 4;
      final from = ((partTop + y) * width + partLeft) * 4;
      part.setRange(to, to + partWidth * 4, _rgba, from);
    }
    final edges = lassoEdges(part, partWidth, partHeight);
    for (var y = top; y < bottom; y++) {
      final from = (y - partTop) * partWidth + left - partLeft;
      _values.setRange(y * width + left, y * width + right, edges, from);
    }
    _found.fillRange(row * _columns + first, row * _columns + last + 1, 1);
  }
}

/// How surely each pixel is on an edge, 0 to 1: a dark line at most 8 px wide,
/// or, for less, a change of colour.
@visibleForTesting
Float32List lassoEdges(Uint8List rgba, int width, int height) {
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
  final closed = _closed(gray, width, height);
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

const _labSteps = 4096;

/// The CIE Lab curve from 0 to 1, in [_labSteps] steps.
final Float64List _labTable = Float64List.fromList([
  for (var i = 0; i <= _labSteps + 1; i++)
    i / _labSteps > 0.008856
        ? math.pow(i / _labSteps, 1 / 3).toDouble()
        : 7.787 * i / _labSteps + 16 / 116,
]);

double _labCurve(double t) {
  final at = (t < 1 ? t : 1.0) * _labSteps;
  final i = at.toInt();
  final low = _labTable[i];
  return low + (_labTable[i + 1] - low) * (at - i);
}

/// The dark lines of [gray] painted over: the brightest of the 9 x 9 pixels
/// around each one, then the darkest of those.
Uint8List _closed(Uint8List gray, int width, int height) {
  final bright = _brightest(gray, width, height);
  for (var i = 0; i < bright.length; i++) {
    bright[i] = 255 - bright[i];
  }
  final closed = _brightest(bright, width, height);
  for (var i = 0; i < closed.length; i++) {
    closed[i] = 255 - closed[i];
  }
  return closed;
}

/// The brightest of the 9 x 9 pixels around each one, first along the rows and
/// then along the columns.
Uint8List _brightest(Uint8List values, int width, int height) {
  const reach = 4;
  final rows = Uint8List(values.length);
  final out = Uint8List(values.length);
  for (var d = -reach; d <= reach; d++) {
    final from = math.max(0, -d);
    final to = math.min(width, width - d);
    for (var row = 0; row < values.length; row += width) {
      for (var i = row + from; i < row + to; i++) {
        final v = values[i + d];
        if (v > rows[i]) rows[i] = v;
      }
    }
  }
  for (var y = 0; y < height; y++) {
    final row = y * width;
    final end = math.min(height - 1, y + reach);
    for (var j = math.max(0, y - reach); j <= end; j++) {
      final shift = (j - y) * width;
      for (var i = row; i < row + width; i++) {
        final v = rows[i + shift];
        if (v > out[i]) out[i] = v;
      }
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
  // The border mirrors: beside the first pixel lies the second.
  final near = math.min(1, width - 1);
  for (var y = 0; y < height; y++) {
    final up = _mirror(y - 1, height) * width;
    final row = y * width;
    final down = _mirror(y + 1, height) * width;
    for (var x = 0; x < width; x++) {
      final l = x > 0 ? x - 1 : near;
      final r = x < width - 1 ? x + 1 : width - 1 - near;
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
