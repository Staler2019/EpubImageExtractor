import 'dart:typed_data';
import 'dart:ui' show Offset;

/// The border of the ones in [mask], in its pixels, as closed lines: one round
/// each part, and one the other way round each hole. Filled together they give
/// the part back, smoothed by about a pixel.
///
/// Marching squares over the blurred mask with zeros all round it, so that
/// what touches the picture's border ends exactly there.
List<List<Offset>> maskOutlines(Uint8List mask, int width, int height) =>
    _Outliner(_blurred(mask, width, height), width, height).trace();

/// [mask] with each pixel mixed 2 : 1 with those beside it, both ways.
Float32List _blurred(Uint8List mask, int width, int height) {
  final rows = Float32List(mask.length);
  final out = Float32List(mask.length);
  for (var y = 0, i = 0; y < height; y++) {
    for (var x = 0; x < width; x++, i++) {
      final before = mask[x > 0 ? i - 1 : i];
      final after = mask[x < width - 1 ? i + 1 : i];
      rows[i] = (before + 2 * mask[i] + after) / 4;
    }
  }
  for (var y = 0, i = 0; y < height; y++) {
    for (var x = 0; x < width; x++, i++) {
      final above = rows[y > 0 ? i - width : i];
      final below = rows[y < height - 1 ? i + width : i];
      out[i] = (above + 2 * rows[i] + below) / 4;
    }
  }
  return out;
}

/// Links the places where the border passes between two pixels.
///
/// Each pair of neighbours has a number: even for a pixel and the one to its
/// right, odd for a pixel and the one below. Pixels one step outside count.
class _Outliner {
  _Outliner(this.values, this.width, this.height)
    : next = Int32List(2 * (width + 2) * (height + 2)) {
    next.fillRange(0, next.length, -1);
  }

  final Float32List values;
  final int width;
  final int height;

  /// The pair where the border goes on after each one, or -1.
  final Int32List next;

  /// Corners of the picture the border turns at after a pair.
  final corners = <int, Offset>{};

  double _at(int x, int y) =>
      x < 0 || y < 0 || x >= width || y >= height ? 0 : values[y * width + x];

  int _toRight(int x, int y) => 2 * ((y + 1) * (width + 2) + x + 1);
  int _toBelow(int x, int y) => _toRight(x, y) + 1;

  List<List<Offset>> trace() {
    for (var y = -1; y < height; y++) {
      for (var x = -1; x < width; x++) {
        _link(x, y);
      }
    }
    final lines = <List<Offset>>[];
    for (var first = 0; first < next.length; first++) {
      if (next[first] < 0) continue;
      final line = <Offset>[];
      var pair = first;
      while (next[pair] >= 0) {
        _add(line, _crossing(pair));
        final corner = corners[pair];
        if (corner != null) _add(line, corner);
        final after = next[pair];
        next[pair] = -1;
        pair = after;
      }
      if (line.length >= 3) lines.add(line);
    }
    return lines;
  }

  /// Links the pairs between the pixel at [x], [y] and the three after it.
  void _link(int x, int y) {
    final a = _at(x, y);
    final b = _at(x + 1, y);
    final c = _at(x + 1, y + 1);
    final d = _at(x, y + 1);
    final inside =
        (a >= 0.5 ? 1 : 0) |
        (b >= 0.5 ? 2 : 0) |
        (c >= 0.5 ? 4 : 0) |
        (d >= 0.5 ? 8 : 0);
    if (inside == 0 || inside == 15) return;
    final top = _toRight(x, y);
    final right = _toBelow(x + 1, y);
    final bottom = _toRight(x, y + 1);
    final left = _toBelow(x, y);
    // Whether two opposite pixels hang together.
    final joined = a + b + c + d >= 2;
    switch (inside) {
      case 1:
        _join(top, left, x, y);
      case 2:
        _join(right, top, x, y);
      case 4:
        _join(bottom, right, x, y);
      case 8:
        _join(left, bottom, x, y);
      case 3:
        next[right] = left;
      case 6:
        next[bottom] = top;
      case 12:
        next[left] = right;
      case 9:
        next[top] = bottom;
      case 14:
        next[left] = top;
      case 13:
        next[top] = right;
      case 11:
        next[right] = bottom;
      case 7:
        next[bottom] = left;
      case 5:
        next[top] = joined ? right : left;
        next[bottom] = joined ? left : right;
      case 10:
        next[right] = joined ? bottom : top;
        next[left] = joined ? top : bottom;
    }
  }

  /// Links [from] to [to] round a single pixel, by way of the picture's corner
  /// if that is where it lies.
  void _join(int from, int to, int x, int y) {
    next[from] = to;
    final atSide = x < 0 || x == width - 1;
    final atEnd = y < 0 || y == height - 1;
    if (atSide && atEnd) {
      corners[from] = Offset(
        x < 0 ? 0 : width.toDouble(),
        y < 0 ? 0 : height.toDouble(),
      );
    }
  }

  /// Where the border passes between the two pixels of [pair].
  Offset _crossing(int pair) {
    final cell = pair ~/ 2;
    final x = cell % (width + 2) - 1;
    final y = cell ~/ (width + 2) - 1;
    final from = _at(x, y);
    if (pair.isEven) {
      if (x < 0) return Offset(0, y + 0.5);
      if (x == width - 1) return Offset(width.toDouble(), y + 0.5);
      return Offset(x + 0.5 + (0.5 - from) / (_at(x + 1, y) - from), y + 0.5);
    }
    if (y < 0) return Offset(x + 0.5, 0);
    if (y == height - 1) return Offset(x + 0.5, height.toDouble());
    return Offset(x + 0.5, y + 0.5 + (0.5 - from) / (_at(x, y + 1) - from));
  }

  /// Adds [p] to [line], in place of the last point if that lies on the way.
  static void _add(List<Offset> line, Offset p) {
    final n = line.length;
    if (n >= 2) {
      final a = line[n - 1] - line[n - 2];
      final b = p - line[n - 1];
      if ((a.dx * b.dy - a.dy * b.dx).abs() < 1e-6) line.removeLast();
    }
    line.add(p);
  }
}
