import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'lasso_fill.dart';

/// Which pixels of a part of a picture belong to a loop. [mask] holds ones and
/// zeros on a grid of [width] x [height] laid over [part], in picture pixels.
typedef LassoInside = ({Uint8List mask, int width, int height, Rect part});

/// The longest side of the grid worked on.
const _gridSide = 768;

/// The most of the grid's pixels that [refineLassoInside]'s reach spans.
const _gridReach = 22.0;

/// Finds what [loop], drawn with a finger on a [width] x [height] RGBA picture,
/// was meant to go round. The line may be up to [reach] pixels off.
///
/// What lies deeper inside or farther outside than that is sure. In between,
/// each pixel goes to the side whose colours it has, with the border along the
/// edges of the picture: GrabCut (Rother et al., 2004). The middle of a slim
/// loop is always sure.
///
/// The constants are those an acceptance with a user's own loops was judged
/// with: see the ledger of feat/cutout-lasso. The same input always gives the
/// same result.
///
/// Null when there is nothing to tell apart, or when it takes more than
/// [maxWork] steps: the loop then has to do as drawn.
LassoInside? refineLassoInside(
  Uint8List rgba,
  int width,
  int height,
  List<Offset> loop, {
  required double reach,
  int maxWork = 100000000,
}) {
  final part = _partFor(loop, width, height, reach);
  final w = math.max(1, (part.width * part.scale).round());
  final h = math.max(1, (part.height * part.scale).round());
  final fill = rasterizeLasso(
    [
      [
        for (final p in loop)
          Offset(
            (p.dx - part.left) * w / part.width,
            (p.dy - part.top) * h / part.height,
          ),
      ],
    ],
    w,
    h,
  );
  if (fill == null) return null;
  final inside = Uint8List(w * h);
  for (var y = 0, i = 0; y < fill.height; y++) {
    final row = (fill.top + y) * w + fill.left;
    for (var x = 0; x < fill.width; x++, i++) {
      if (fill.coverage[i] >= 128) inside[row + x] = 1;
    }
  }

  final zones = _zones(inside, w, h, reach * w / part.width);
  final cut = _ColourCut(
    _shrunk(rgba, width, part, w, h),
    w,
    h,
    zones,
    inside,
    maxWork,
  );
  if (!cut.run()) return null;
  return (
    mask: _connected(inside, zones, w, h),
    width: w,
    height: h,
    part: Rect.fromLTWH(
      part.left.toDouble(),
      part.top.toDouble(),
      part.width.toDouble(),
      part.height.toDouble(),
    ),
  );
}

typedef _Part = ({int left, int top, int width, int height, double scale});

/// The part of the picture to look at, and how much smaller the grid is: the
/// whole picture as it fits the screen, and less of it, but finer, when it was
/// enlarged for drawing.
_Part _partFor(List<Offset> loop, int width, int height, double reach) {
  final xs = loop.map((p) => p.dx);
  final ys = loop.map((p) => p.dy);
  final left = xs.reduce(math.min);
  final right = xs.reduce(math.max);
  final top = ys.reduce(math.min);
  final bottom = ys.reduce(math.max);
  final needed = math.max(right - left, bottom - top) + 4 * reach;
  final fine = math.min(_gridReach / reach, _gridSide / needed);
  final whole = _gridSide / math.max(width, height);
  final scale = math.min(1.0, math.max(whole, fine));
  final side = (_gridSide / scale).round();
  final w = math.min(width, side);
  final h = math.min(height, side);
  return (
    left: ((left + right - w) / 2).round().clamp(0, width - w),
    top: ((top + bottom - h) / 2).round().clamp(0, height - h),
    width: w,
    height: h,
    scale: scale,
  );
}

/// The [part] of a picture [stride] pixels wide as [w] x [h] RGB pixels, each
/// the mean of those it stands for.
Uint8List _shrunk(Uint8List rgba, int stride, _Part part, int w, int h) {
  final out = Uint8List(w * h * 3);
  for (var y = 0, o = 0; y < h; y++) {
    final y0 = y * part.height ~/ h;
    final y1 = math.max(y0 + 1, (y + 1) * part.height ~/ h);
    for (var x = 0; x < w; x++, o += 3) {
      final x0 = x * part.width ~/ w;
      final x1 = math.max(x0 + 1, (x + 1) * part.width ~/ w);
      var r = 0, g = 0, b = 0;
      for (var j = part.top + y0; j < part.top + y1; j++) {
        final row = (j * stride + part.left) * 4;
        for (var p = row + x0 * 4; p < row + x1 * 4; p += 4) {
          r += rgba[p];
          g += rgba[p + 1];
          b += rgba[p + 2];
        }
      }
      final count = (y1 - y0) * (x1 - x0);
      out[o] = r ~/ count;
      out[o + 1] = g ~/ count;
      out[o + 2] = b ~/ count;
    }
  }
  return out;
}

/// What is known of a pixel before looking at its colour.
const _outside = 0;
const _inside = 1;
const _open = 2;

Uint8List _zones(Uint8List inside, int w, int h, double reach) {
  final deep = _squaredDistances(inside, w, h, 0);
  final away = _squaredDistances(inside, w, h, 1);
  final deepest = math.sqrt(deep.reduce(math.max));
  // At most half the way in, so that a slim loop keeps a middle.
  final inner = math.min(reach, deepest / 2);
  return Uint8List.fromList([
    for (var i = 0; i < inside.length; i++)
      deep[i] > inner * inner
          ? _inside
          : away[i] < reach * reach
          ? _open
          : _outside,
  ]);
}

/// The squared distance of each pixel to the nearest one of [mask] that is
/// [value]; huge when there is none (Felzenszwalb and Huttenlocher, 2012).
Float64List _squaredDistances(Uint8List mask, int w, int h, int value) {
  const huge = 1e12;
  final out = Float64List(mask.length);
  for (var i = 0; i < out.length; i++) {
    out[i] = mask[i] == value ? 0 : huge;
  }
  final longest = math.max(w, h);
  final line = Float64List(longest);
  final lowest = Int32List(longest);
  final from = Float64List(longest + 1);
  void along(int start, int step, int n) {
    for (var i = 0; i < n; i++) {
      line[i] = out[start + i * step];
    }
    double meet(int p, int q) =>
        (line[q] + q * q - line[p] - p * p) / (2 * (q - p));
    var k = 0;
    lowest[0] = 0;
    from[0] = -huge;
    from[1] = huge;
    for (var q = 1; q < n; q++) {
      var at = meet(lowest[k], q);
      while (k > 0 && at <= from[k]) {
        k--;
        at = meet(lowest[k], q);
      }
      k++;
      lowest[k] = q;
      from[k] = at;
      from[k + 1] = huge;
    }
    k = 0;
    for (var q = 0; q < n; q++) {
      while (from[k + 1] < q) {
        k++;
      }
      final d = q - lowest[k];
      out[start + q * step] = d * d + line[lowest[k]];
    }
  }

  for (var x = 0; x < w; x++) {
    along(x, w, h);
  }
  for (var y = 0; y < h; y++) {
    along(y * w, 1, w);
  }
  return out;
}

/// The ones of [mask] that hang together with a sure inside.
Uint8List _connected(Uint8List mask, Uint8List zones, int w, int h) {
  final out = Uint8List(mask.length);
  final todo = Int32List(mask.length);
  var left = 0;
  void take(int i) {
    if (out[i] == 1 || mask[i] == 0) return;
    out[i] = 1;
    todo[left++] = i;
  }

  for (var i = 0; i < mask.length; i++) {
    if (zones[i] == _inside) take(i);
  }
  while (left > 0) {
    final i = todo[--left];
    final x = i % w;
    if (x > 0) take(i - 1);
    if (x < w - 1) take(i + 1);
    if (i >= w) take(i - w);
    if (i < mask.length - w) take(i + w);
  }
  return out;
}

/// Decides the open pixels by colour and by the edges between them.
class _ColourCut {
  _ColourCut(
    this.rgb,
    this.width,
    this.height,
    this.zones,
    this.inside,
    this.maxWork,
  );

  static const _rounds = 3;

  /// What it costs to part two neighbours of the same colour.
  static const _bond = 50.0;

  /// At most this many pixels of each side are looked at to learn its colours.
  static const _samples = 8000;

  final Uint8List rgb;
  final int width;
  final int height;
  final Uint8List zones;

  /// The answer so far, changed in place.
  final Uint8List inside;
  final int maxWork;

  /// False when there is nothing to tell apart, or it takes too long; [inside]
  /// is then of no use.
  bool run() {
    final open = [
      for (var i = 0; i < zones.length; i++)
        if (zones[i] == _open) i,
    ];
    if (open.isEmpty) return false;
    final at = Int32List.fromList(open);
    final number = Int32List(zones.length)..fillRange(0, zones.length, -1);
    for (var v = 0; v < at.length; v++) {
      number[at[v]] = v;
    }

    final softness = _softness();
    final beside = Int32List(at.length * 8);
    final bonds = Float64List(at.length * 8);
    // Bonds to pixels that are sure, more to the inside counting as more.
    final pull = Float64List(at.length);
    for (var v = 0; v < at.length; v++) {
      final i = at[v];
      final x = i % width;
      final y = i ~/ width;
      for (var way = 0; way < 8; way++) {
        final e = v * 8 + way;
        beside[e] = -1;
        final nx = x + GridCut.dx[way];
        final ny = y + GridCut.dy[way];
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        final j = ny * width + nx;
        final aslant = nx != x && ny != y;
        final bond =
            _bond *
            (aslant ? math.sqrt1_2 : 1) *
            math.exp(-softness * _difference(i, j));
        if (number[j] >= 0) {
          beside[e] = number[j];
          bonds[e] = bond;
        } else {
          pull[v] += zones[j] == _inside ? bond : -bond;
        }
      }
    }

    final cut = GridCut(beside, bonds, maxWork);
    final leaning = Float64List(at.length);
    final here = _ColourMixture(rgb);
    final there = _ColourMixture(rgb);
    for (var round = 0; round < _rounds; round++) {
      final (ins, outs) = (_some(1), _some(0));
      if (ins.isEmpty || outs.isEmpty) return false;
      if (round == 0) {
        there.start(outs);
        here.start(ins);
      }
      there.improve(outs);
      here.improve(ins);
      for (var v = 0; v < at.length; v++) {
        leaning[v] = there.cost(at[v]) - here.cost(at[v]) + pull[v];
      }
      if (!cut.run(leaning)) return false;
      for (var v = 0; v < at.length; v++) {
        inside[at[v]] = cut.isInside(v) ? 1 : 0;
      }
    }
    return true;
  }

  /// At most [_samples] of the pixels now [side], evenly spread.
  Int32List _some(int side) {
    var all = 0;
    for (final v in inside) {
      if (v == side) all++;
    }
    final step = math.max(1.0, all / _samples);
    final out = <int>[];
    var next = 0.0;
    for (var i = 0, seen = 0; i < inside.length; i++) {
      if (inside[i] != side) continue;
      if (seen++ < next) continue;
      out.add(i);
      next += step;
    }
    return Int32List.fromList(out);
  }

  double _difference(int i, int j) {
    final r = rgb[i * 3] - rgb[j * 3];
    final g = rgb[i * 3 + 1] - rgb[j * 3 + 1];
    final b = rgb[i * 3 + 2] - rgb[j * 3 + 2];
    return (r * r + g * g + b * b).toDouble();
  }

  /// How fast a bond gives way: slower on a picture full of changes.
  double _softness() {
    if (width < 3 || height < 2) return 0;
    var sum = 0.0;
    for (var y = 1; y < height; y++) {
      for (var x = 1; x < width - 1; x++) {
        final i = y * width + x;
        sum +=
            _difference(i, i - 1) +
            _difference(i, i - width - 1) +
            _difference(i, i - width) +
            _difference(i, i - width + 1);
      }
    }
    return sum == 0 ? 0 : 2 * (height - 1) * (width - 2) / sum;
  }
}

/// The colours of one side: five Gaussians in RGB.
class _ColourMixture {
  _ColourMixture(this.rgb);

  static const _parts = 5;

  /// k-means ends differently from different places; so many starts, the
  /// tightest kept, came out the same for every seed tried.
  static const _starts = 30;
  static const _kMeansRounds = 10;

  /// Numbers kept for a part: its factor, mean and inverse covariance.
  static const _size = 10;

  final Uint8List rgb;
  final _model = Float64List(_parts * _size);
  final _weights = Float64List(_parts);

  /// Learns the colours of [pixels] from nothing.
  void start(Int32List pixels) => _learn(pixels, _grouped(pixels));

  /// Learns them again, each pixel going to the part that fits it best now.
  void improve(Int32List pixels) {
    final part = Uint8List(pixels.length);
    for (var i = 0; i < pixels.length; i++) {
      var most = -1.0;
      for (var k = 0; k < _parts; k++) {
        if (_weights[k] == 0) continue;
        final fit = _fit(k, pixels[i]) / _weights[k];
        if (fit > most) {
          most = fit;
          part[i] = k;
        }
      }
    }
    _learn(pixels, part);
  }

  /// How badly [pixel] fits: minus the logarithm of its likelihood.
  double cost(int pixel) {
    var sum = 0.0;
    for (var k = 0; k < _parts; k++) {
      if (_weights[k] > 0) sum += _fit(k, pixel);
    }
    return -math.log(math.max(sum, 1e-300));
  }

  double _fit(int k, int pixel) {
    final m = k * _size;
    final x = rgb[pixel * 3] - _model[m + 1];
    final y = rgb[pixel * 3 + 1] - _model[m + 2];
    final z = rgb[pixel * 3 + 2] - _model[m + 3];
    final squared =
        x * x * _model[m + 4] +
        y * y * _model[m + 5] +
        z * z * _model[m + 6] +
        2 *
            (x * y * _model[m + 7] +
                x * z * _model[m + 8] +
                y * z * _model[m + 9]);
    return _model[m] * math.exp(-0.5 * squared);
  }

  void _learn(Int32List pixels, Uint8List part) {
    final sums = Float64List(_parts * _size);
    for (var i = 0; i < pixels.length; i++) {
      final s = part[i] * _size;
      final r = rgb[pixels[i] * 3];
      final g = rgb[pixels[i] * 3 + 1];
      final b = rgb[pixels[i] * 3 + 2];
      sums[s] += 1;
      sums[s + 1] += r;
      sums[s + 2] += g;
      sums[s + 3] += b;
      sums[s + 4] += r * r;
      sums[s + 5] += g * g;
      sums[s + 6] += b * b;
      sums[s + 7] += r * g;
      sums[s + 8] += r * b;
      sums[s + 9] += g * b;
    }
    for (var k = 0; k < _parts; k++) {
      final m = k * _size;
      final n = sums[m];
      _weights[k] = n / pixels.length;
      if (n == 0) continue;
      final x = sums[m + 1] / n;
      final y = sums[m + 2] / n;
      final z = sums[m + 3] / n;
      var xx = sums[m + 4] / n - x * x;
      var yy = sums[m + 5] / n - y * y;
      var zz = sums[m + 6] / n - z * z;
      final xy = sums[m + 7] / n - x * y;
      final xz = sums[m + 8] / n - x * z;
      final yz = sums[m + 9] / n - y * z;
      double volume() =>
          xx * (yy * zz - yz * yz) -
          xy * (xy * zz - yz * xz) +
          xz * (xy * yz - yy * xz);
      var v = volume();
      if (v <= 1e-6) {
        // All of one colour, or of shades of it.
        xx += 0.01;
        yy += 0.01;
        zz += 0.01;
        v = math.max(volume(), 1e-9);
      }
      _model[m] = _weights[k] / math.sqrt(v);
      _model[m + 1] = x;
      _model[m + 2] = y;
      _model[m + 3] = z;
      _model[m + 4] = (yy * zz - yz * yz) / v;
      _model[m + 5] = (xx * zz - xz * xz) / v;
      _model[m + 6] = (xx * yy - xy * xy) / v;
      _model[m + 7] = (xz * yz - xy * zz) / v;
      _model[m + 8] = (xy * yz - xz * yy) / v;
      _model[m + 9] = (xy * xz - xx * yz) / v;
    }
  }

  /// The part each of [pixels] goes to first.
  Uint8List _grouped(Int32List pixels) {
    // Pages have few colours: each one is worked on once, with its count.
    final numbers = <int, int>{};
    final colours = Float64List(pixels.length * 3);
    final counts = Float64List(pixels.length);
    final colourOf = Int32List(pixels.length);
    for (var i = 0; i < pixels.length; i++) {
      final p = pixels[i] * 3;
      final key = rgb[p] << 16 | rgb[p + 1] << 8 | rgb[p + 2];
      final c = numbers.putIfAbsent(key, () {
        final next = numbers.length;
        for (var j = 0; j < 3; j++) {
          colours[next * 3 + j] = rgb[p + j].toDouble();
        }
        return next;
      });
      colourOf[i] = c;
      counts[c]++;
    }

    final n = numbers.length;
    final random = math.Random(1);
    final part = Uint8List(n);
    var best = Uint8List(n);
    var least = double.infinity;
    for (var start = 0; start < _starts; start++) {
      final spread = _kMeans(colours, counts, n, pixels.length, part, random);
      if (spread < least) {
        least = spread;
        best = Uint8List.fromList(part);
      }
    }
    return Uint8List.fromList([for (final c in colourOf) best[c]]);
  }

  /// Groups the first [n] of [colours], each there [counts] times and [total]
  /// in all, into [part]. Returns how far they are from their means.
  static double _kMeans(
    Float64List colours,
    Float64List counts,
    int n,
    int total,
    Uint8List part,
    math.Random random,
  ) {
    final means = Float64List(_parts * 3);
    // First means far apart: each is drawn by its distance to those before.
    final nearest = Float64List(n)..fillRange(0, n, 1e18);
    var drawn = 0;
    var left = random.nextDouble() * total;
    for (; drawn < n - 1; drawn++) {
      left -= counts[drawn];
      if (left <= 0) break;
    }
    for (var k = 0; k < _parts; k++) {
      final x = means[k * 3] = colours[drawn * 3];
      final y = means[k * 3 + 1] = colours[drawn * 3 + 1];
      final z = means[k * 3 + 2] = colours[drawn * 3 + 2];
      var sum = 0.0;
      for (var i = 0; i < n; i++) {
        final dx = colours[i * 3] - x;
        final dy = colours[i * 3 + 1] - y;
        final dz = colours[i * 3 + 2] - z;
        final d = dx * dx + dy * dy + dz * dz;
        if (d < nearest[i]) nearest[i] = d;
        sum += nearest[i] * counts[i];
      }
      left = random.nextDouble() * sum;
      for (drawn = 0; drawn < n - 1; drawn++) {
        left -= nearest[drawn] * counts[drawn];
        if (left <= 0) break;
      }
    }

    part.fillRange(0, n, _parts);
    final sums = Float64List(_parts * 4);
    var spread = 0.0;
    for (var round = 0; round < _kMeansRounds; round++) {
      sums.fillRange(0, sums.length, 0);
      spread = 0;
      var moved = false;
      for (var i = 0; i < n; i++) {
        final x = colours[i * 3];
        final y = colours[i * 3 + 1];
        final z = colours[i * 3 + 2];
        var to = 0;
        var least = 1e18;
        for (var k = 0; k < _parts; k++) {
          final dx = x - means[k * 3];
          final dy = y - means[k * 3 + 1];
          final dz = z - means[k * 3 + 2];
          final d = dx * dx + dy * dy + dz * dz;
          if (d < least) {
            least = d;
            to = k;
          }
        }
        if (part[i] != to) {
          part[i] = to;
          moved = true;
        }
        final count = counts[i];
        spread += least * count;
        sums[to * 4] += count;
        sums[to * 4 + 1] += x * count;
        sums[to * 4 + 2] += y * count;
        sums[to * 4 + 3] += z * count;
      }
      if (!moved) break;
      for (var k = 0; k < _parts; k++) {
        final count = sums[k * 4];
        if (count == 0) continue;
        for (var j = 0; j < 3; j++) {
          means[k * 3 + j] = sums[k * 4 + 1 + j] / count;
        }
      }
    }
    return spread;
  }
}

/// The cheapest border between the inside and the outside on pixels with eight
/// neighbours (Boykov and Kolmogorov, 2004): two trees grow, one from each
/// side, and where they meet as much is sent along as the way will take.
@visibleForTesting
class GridCut {
  /// [beside] has the number of each pixel's eight neighbours or -1, and
  /// [bonds] what it costs to part them.
  GridCut(this.beside, Float64List bonds, this.maxWork)
    : room = Float64List.fromList(bonds),
      back = Int32List(beside.length),
      excess = Float64List(beside.length ~/ 8),
      given = Float64List(beside.length ~/ 8),
      parent = Int32List(beside.length ~/ 8),
      seen = Int32List(beside.length ~/ 8),
      depth = Int32List(beside.length ~/ 8),
      outer = Uint8List(beside.length ~/ 8),
      next = Int32List(beside.length ~/ 8) {
    for (var e = 0; e < beside.length; e++) {
      back[e] = beside[e] < 0 ? -1 : beside[e] * 8 + 7 - e % 8;
    }
  }

  static const dx = [-1, 0, 1, -1, 1, -1, 0, 1];
  static const dy = [-1, -1, -1, 0, 0, 1, 1, 1];

  /// Instead of the way to a parent.
  static const _root = -1;
  static const _free = -2;
  static const _orphan = -3;

  /// Marks a pixel that is not waiting, and the end of those that are.
  static const _idle = -1;
  static const _end = -2;

  final Int32List beside;
  final int maxWork;

  /// What each way to a neighbour still takes, and the same way backwards.
  final Float64List room;
  final Int32List back;

  /// What a pixel can still send, or if less than 0 take.
  final Float64List excess;

  /// What it was given in the round before.
  final Float64List given;

  /// The way to its parent in the tree.
  final Int32List parent;

  /// When [depth], its distance to the root, was last right.
  final Int32List seen;
  final Int32List depth;

  /// Whether it is in the outside's tree.
  final Uint8List outer;

  /// The pixels at the trees' ends, waiting for their turn to grow.
  final Int32List next;
  int _first = _end;
  int _last = _end;

  final _orphans = <int>[];
  int _time = 0;
  int _work = 0;

  /// Whether [pixel] is on the inside of the border found.
  bool isInside(int pixel) => outer[pixel] == 0;

  /// Finds the border for pixels that lean to the inside by [leaning]. What was
  /// sent for the leaning before still stands. False when it takes too long.
  bool run(Float64List leaning) {
    for (var v = 0; v < excess.length; v++) {
      excess[v] += leaning[v] - given[v];
      given[v] = leaning[v];
    }
    next.fillRange(0, next.length, _idle);
    _first = _last = _end;
    _time = 0;
    seen.fillRange(0, seen.length, 0);
    for (var v = 0; v < excess.length; v++) {
      outer[v] = excess[v] < 0 ? 1 : 0;
      parent[v] = excess[v] == 0 ? _free : _root;
      depth[v] = 1;
      if (excess[v] != 0) _wait(v);
    }
    while (true) {
      final bridge = _grow();
      if (_work > maxWork) return false;
      if (bridge < 0) return true;
      _send(bridge);
      _time++;
      while (_orphans.isNotEmpty) {
        _adopt(_orphans.removeLast());
      }
    }
  }

  void _wait(int v) {
    if (next[v] != _idle) return;
    next[v] = _end;
    if (_first == _end) {
      _first = v;
    } else {
      next[_last] = v;
    }
    _last = v;
  }

  /// Grows the trees until they meet: the way from the inside's to the
  /// outside's, or -1 when they never do.
  int _grow() {
    while (_first != _end) {
      final v = _first;
      _work++;
      if (parent[v] != _free) {
        final side = outer[v];
        for (var e = v * 8; e < v * 8 + 8; e++) {
          final u = beside[e];
          if (u < 0) continue;
          final way = side == 0 ? e : back[e];
          if (room[way] == 0) continue;
          if (parent[u] == _free) {
            outer[u] = side;
            _hang(u, back[e], v);
            _wait(u);
          } else if (outer[u] != side) {
            return way;
          } else if (depth[u] > depth[v] + 1 && seen[u] <= seen[v]) {
            _hang(u, back[e], v);
          }
        }
      }
      _first = next[v];
      next[v] = _idle;
    }
    return -1;
  }

  void _hang(int u, int way, int on) {
    parent[u] = way;
    seen[u] = seen[on];
    depth[u] = depth[on] + 1;
  }

  /// Sends what the way through [bridge] takes, from root to root. Pixels cut
  /// off by it become orphans.
  void _send(int bridge) {
    final ends = [beside[back[bridge]], beside[bridge]];
    var most = room[bridge];
    for (var side = 0; side < 2; side++) {
      var v = ends[side];
      while (parent[v] >= 0) {
        _work++;
        final e = parent[v];
        most = math.min(most, room[side == 0 ? back[e] : e]);
        v = beside[e];
      }
      most = math.min(most, excess[v].abs());
    }
    room[bridge] -= most;
    room[back[bridge]] += most;
    for (var side = 0; side < 2; side++) {
      var v = ends[side];
      while (parent[v] >= 0) {
        _work++;
        final e = parent[v];
        final way = side == 0 ? back[e] : e;
        room[way] -= most;
        room[back[way]] += most;
        if (room[way] == 0) _cutOff(v);
        v = beside[e];
      }
      excess[v] += side == 0 ? -most : most;
      if (excess[v] == 0) _cutOff(v);
    }
  }

  void _cutOff(int v) {
    parent[v] = _orphan;
    _orphans.add(v);
  }

  /// Hangs [v] on the neighbour of its tree nearest to the root, or sets it
  /// free.
  void _adopt(int v) {
    _work++;
    const never = 1 << 30;
    final side = outer[v];
    var best = -1;
    var least = never;
    for (var e = v * 8; e < v * 8 + 8; e++) {
      final u = beside[e];
      if (u < 0 || outer[u] != side || parent[u] == _free) continue;
      if (room[side == 0 ? back[e] : e] == 0) continue;
      var d = _toRoot(u, never);
      if (d == never) continue;
      if (d + 1 < least) {
        least = d + 1;
        best = e;
      }
      // Those on the way need not be asked again.
      for (var w = u; seen[w] != _time; w = beside[parent[w]]) {
        _work++;
        seen[w] = _time;
        depth[w] = d--;
      }
    }
    if (best >= 0) {
      parent[v] = best;
      seen[v] = _time;
      depth[v] = least;
      return;
    }
    parent[v] = _free;
    seen[v] = 0;
    for (var e = v * 8; e < v * 8 + 8; e++) {
      final u = beside[e];
      if (u < 0 || outer[u] != side || parent[u] == _free) continue;
      if (room[side == 0 ? back[e] : e] != 0) _wait(u);
      if (parent[u] >= 0 && beside[parent[u]] == v) _cutOff(u);
    }
  }

  /// How far [from] is from its root, or [never] when it hangs on an orphan.
  int _toRoot(int from, int never) {
    var d = 0;
    for (var u = from; ; u = beside[parent[u]]) {
      _work++;
      if (seen[u] == _time) return d + depth[u];
      d++;
      if (parent[u] == _orphan) return never;
      if (parent[u] == _root) {
        seen[u] = _time;
        depth[u] = 1;
        return d;
      }
    }
  }
}
