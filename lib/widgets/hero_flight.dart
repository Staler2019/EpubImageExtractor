import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../utils/hero_rect.dart';

/// The flying copy of a thumbnail between its gallery cell and the viewer's
/// picture (Motion board: 「被點的縮圖從格子位置放大成全螢幕大圖（Hero）」).
///
/// Lies over both, fills its parent and takes no input. Every frame it reads
/// the two ends anew, so a cell or a pane that moves during the flight is
/// followed. It paints nothing while [image] is not decoded, while a getter
/// returns null, and outside an animation at either end.
class HeroFlight extends StatefulWidget {
  /// Creates the flight layer.
  const HeroFlight({
    super.key,
    required this.image,
    required this.progress,
    required this.cell,
    required this.shown,
    required this.area,
  });

  /// The picture to fly, ideally the thumbnail the cell already decoded.
  final ImageProvider image;

  /// 0 = at the cell, 1 = at the shown picture.
  final Animation<double> progress;

  /// The cell's global rect, or null when it is not on screen.
  final Rect? Function() cell;

  /// The global rect where the viewer draws a picture of the given size.
  final Rect? Function(Size picture) shown;

  /// The global rect the viewer clips its picture to.
  final Rect? Function() area;

  @override
  State<HeroFlight> createState() => _HeroFlightState();
}

class _HeroFlightState extends State<HeroFlight> {
  ImageStream? _stream;
  ImageInfo? _info;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (error, stackTrace) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(HeroFlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream;
    stream.addListener(_listener);
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    setState(() {
      _info?.dispose();
      _info = info;
    });
  }

  RenderBox? _box() {
    final box = context.findRenderObject();
    if (!mounted || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return box;
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: const Key('hero-flight'),
      size: Size.infinite,
      painter: _FlightPainter(
        image: _info?.image,
        progress: widget.progress,
        cell: widget.cell,
        shown: widget.shown,
        area: widget.area,
        box: _box,
      ),
    );
  }
}

class _FlightPainter extends CustomPainter {
  _FlightPainter({
    required this.image,
    required this.progress,
    required this.cell,
    required this.shown,
    required this.area,
    required this.box,
  }) : super(repaint: progress);

  final ui.Image? image;
  final Animation<double> progress;
  final Rect? Function() cell;
  final Rect? Function(Size picture) shown;
  final Rect? Function() area;
  final RenderBox? Function() box;

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img == null) return;
    final t = progress.value;
    if (!progress.isAnimating && (t <= 0 || t >= 1)) return;
    final picture = Size(img.width.toDouble(), img.height.toDouble());
    final from = cell();
    final to = shown(picture);
    final clip = area();
    final self = box();
    if (from == null || to == null || clip == null || self == null) return;
    Rect local(Rect r) => Rect.fromPoints(
      self.globalToLocal(r.topLeft),
      self.globalToLocal(r.bottomRight),
    );
    final c = local(from);
    final frame = flightFrame(
      picture: picture,
      cell: c,
      shown: local(to),
      t: t,
    );
    canvas.save();
    canvas.clipRect(Rect.lerp(c, local(clip), t)!);
    canvas.drawImageRect(
      img,
      frame.src,
      frame.dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlightPainter oldDelegate) => true;
}
