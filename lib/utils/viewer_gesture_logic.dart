import 'dart:math' as math;
import 'dart:ui';

/// How the current touch gesture on the viewer picture is interpreted.
enum GestureMode { undecided, page, dismiss, zoom, pan, inert, ignore }

/// Result of clamping a pan offset to the zoomed picture bounds.
class ClampResult {
  const ClampResult(this.offset, this.overflowX);

  /// The clamped offset.
  final Offset offset;

  /// wanted.dx - clamped.dx. Positive past the left bound (toward the
  /// previous picture), negative past the right bound.
  final double overflowX;
}

/// Raw-pointer count of one touch session (first finger down until all up).
class TouchSession {
  const TouchSession(this.downCount, this.multiTouched);

  static const idle = TouchSession(0, false);

  final int downCount;
  final bool multiTouched;

  TouchSession pointerDown() {
    final count = downCount + 1;
    return TouchSession(count, multiTouched || count >= 2);
  }

  TouchSession pointerUp() {
    final count = math.max(0, downCount - 1);
    if (count == 0) return idle;
    return TouchSession(count, multiTouched);
  }
}

/// Pure decisions for the full-screen viewer gestures.
abstract final class ViewerGestureLogic {
  static const double dismissDistance = 120;
  static const double flingVelocity = 700;
  static const double axisSlop = 8;
  static const double pageSnapFraction = 0.25;
  static const double minScale = 1;
  static const double maxScale = 4;

  static GestureMode startMode({
    required int pointerCount,
    required double startX,
    required double viewportWidth,
    required double insetLeft,
    required double insetRight,
    required double scale,
    required bool multiTouched,
  }) {
    if (pointerCount >= 2) return GestureMode.zoom;
    if (multiTouched) {
      return scale > 1.01 ? GestureMode.pan : GestureMode.inert;
    }
    if (startX < insetLeft || startX > viewportWidth - insetRight) {
      return GestureMode.ignore;
    }
    return scale > 1.01 ? GestureMode.pan : GestureMode.undecided;
  }

  static GestureMode decideAxis(Offset accumulated) {
    if (accumulated.distance < axisSlop) return GestureMode.undecided;
    if (accumulated.dx.abs() >= accumulated.dy.abs()) return GestureMode.page;
    if (accumulated.dy > 0) return GestureMode.dismiss;
    return GestureMode.page;
  }

  static bool isFinalEnd(int pointerCount) => pointerCount == 0;

  static double clampScale(double scale) =>
      scale.clamp(minScale, maxScale).toDouble();

  static Offset zoomAbout({
    required double scale,
    required Offset offset,
    required Offset focal,
    required Offset focalDelta,
    required double newScale,
  }) => focal - (focal - offset - focalDelta) * (newScale / scale);

  static ClampResult clampOffset(Offset offset, double scale, Size viewport) {
    final minX = viewport.width - viewport.width * scale;
    final minY = viewport.height - viewport.height * scale;
    final clamped = Offset(
      offset.dx.clamp(minX, 0.0).toDouble(),
      offset.dy.clamp(minY, 0.0).toDouble(),
    );
    return ClampResult(clamped, offset.dx - clamped.dx);
  }

  static double accumulateEdge(
    double previous,
    double overflowX,
    double deltaX,
  ) {
    if (overflowX != 0) {
      if (previous != 0 && previous.sign == overflowX.sign) {
        return previous + overflowX;
      }
      return overflowX;
    }
    if (previous == 0) return 0;
    final next = previous + deltaX;
    if (next == 0 || next.sign != previous.sign) return 0;
    return next;
  }

  static int pageRelease({
    required int index,
    required int count,
    required double movedPx,
    required double viewportWidth,
    required double velocityX,
  }) {
    var target = index;
    if (velocityX.abs() > flingVelocity) {
      target = index + (velocityX > 0 ? -1 : 1);
    } else if (movedPx.abs() > viewportWidth * pageSnapFraction) {
      target = index + (movedPx > 0 ? -1 : 1);
    }
    return target.clamp(0, count - 1);
  }

  static bool dismissRelease(double dy, double velocityY) =>
      dy > dismissDistance || velocityY > flingVelocity;
}
