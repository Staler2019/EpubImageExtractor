import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Pixels around a loop, beyond the band searched, that its edges depend on.
const int lassoSnapMargin = 9;

/// Moves [loop], in pixels of a [width] x [height] RGBA picture, onto the edges
/// near it: at most [band] pixels away, and where there is no edge it stays.
/// Inward no point goes farther than a third of the way across the loop, so
/// that the two sides of a slim one do not meet on the same edge.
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
  final inward = _inward(line);
  final edges = _edgesNear(line, band, rgba, width, height);

  const step = 0.5;
  final reach = (band / step).floor();
  final across = 2 * reach + 1;
  final n = line.length;
  final cost = Float32List(n * across);
  final room = _across(line, inward, 3 * band);
  // More than any edge is worth.
  const tooFar = 4.0;
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < across; k++) {
      final offset = (k - reach) * step;
      final p = line[i] + inward[i] * offset;
      final away = offset / band;
      cost[i * across + k] =
          1 -
          _sample(edges, width, height, p) +
          0.6 * away * away +
          (3 * offset > room[i] ? tooFar : 0);
    }
  }
  final path = _cheapestRound(cost, n, across);
  return [
    for (var i = 0; i < n; i++)
      line[i] + inward[i] * ((path[i] - reach) * step),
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

/// The direction into the closed [line], straight across it, at each point.
List<Offset> _inward(List<Offset> line) {
  const near = 4;
  final n = line.length;
  var turn = 0.0;
  for (var i = 0; i < n; i++) {
    final p = line[i] - line[0];
    final q = line[(i + 1) % n] - line[0];
    turn += p.dx * q.dy - q.dx * p.dy;
  }
  final side = turn < 0 ? 1.0 : -1.0;
  return [
    for (var i = 0; i < n; i++)
      () {
        final t = line[(i + near) % n] - line[(i - near) % n];
        return Offset(t.dy, -t.dx) * side / (t.distance + 1e-6);
      }(),
  ];
}

/// How far it is from each point of the closed [line] straight [inward] to
/// where the line comes by again; at most [most].
Float64List _across(List<Offset> line, List<Offset> inward, double most) {
  const cell = 4;
  final cells = <(int, int), List<int>>{};
  for (final (i, p) in line.indexed) {
    (cells[(p.dx ~/ cell, p.dy ~/ cell)] ??= []).add(i);
  }
  final n = line.length;
  final out = Float64List(n)..fillRange(0, n, most);
  for (var i = 0; i < n; i++) {
    final u = inward[i];
    for (var s = 0; s < out[i]; s += cell) {
      final at = line[i] + u * s.toDouble();
      final x = at.dx ~/ cell;
      final y = at.dy ~/ cell;
      for (var cy = y - 1; cy <= y + 1; cy++) {
        for (var cx = x - 1; cx <= x + 1; cx++) {
          for (final j in cells[(cx, cy)] ?? const <int>[]) {
            final d = line[j] - line[i];
            final along = d.dx * u.dx + d.dy * u.dy;
            if (along <= 0 || along >= out[i]) continue;
            if ((d.dx * u.dy - d.dy * u.dx).abs() > 1) continue;
            // Not the line's own bend just beside the point.
            final apart = (i - j).abs();
            if (math.min(apart, n - apart) > along + 2) out[i] = along;
          }
        }
      }
    }
  }
  return out;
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

/// [lassoEdges] for the pixels up to [band] from [line], and 0 elsewhere: the
/// picture is worked on in blocks, and those the line does not come near are
/// left out.
Float32List _edgesNear(
  List<Offset> line,
  double band,
  Uint8List rgba,
  int width,
  int height,
) {
  const block = 64;
  final columns = (width + block - 1) ~/ block;
  final rows = (height + block - 1) ~/ block;
  final near = Uint8List(columns * rows);
  int blockAt(double v, int count) =>
      (v / block).floor().clamp(0, count - 1).toInt();
  // One more, for the pixels a place in between is read from.
  final reach = band + 1;
  for (final p in line) {
    final right = blockAt(p.dx + reach, columns);
    final low = blockAt(p.dy + reach, rows);
    for (var y = blockAt(p.dy - reach, rows); y <= low; y++) {
      for (var x = blockAt(p.dx - reach, columns); x <= right; x++) {
        near[y * columns + x] = 1;
      }
    }
  }

  final out = Float32List(width * height);
  for (var by = 0; by < rows; by++) {
    final top = by * block;
    final bottom = math.min(height, top + block);
    final partTop = math.max(0, top - lassoSnapMargin);
    final partHeight = math.min(height, bottom + lassoSnapMargin) - partTop;
    for (var bx = 0; bx < columns; bx++) {
      if (near[by * columns + bx] == 0) continue;
      final left = bx * block;
      while (bx + 1 < columns && near[by * columns + bx + 1] != 0) {
        bx++;
      }
      final right = math.min(width, (bx + 1) * block);
      final partLeft = math.max(0, left - lassoSnapMargin);
      final partWidth = math.min(width, right + lassoSnapMargin) - partLeft;
      final part = Uint8List(partWidth * partHeight * 4);
      for (var y = 0; y < partHeight; y++) {
        final row = y * partWidth * 4;
        final from = ((partTop + y) * width + partLeft) * 4;
        part.setRange(row, row + partWidth * 4, rgba, from);
      }
      final edges = lassoEdges(part, partWidth, partHeight);
      for (var y = top; y < bottom; y++) {
        final from = (y - partTop) * partWidth + left - partLeft;
        out.setRange(y * width + left, y * width + right, edges, from);
      }
    }
  }
  return out;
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
