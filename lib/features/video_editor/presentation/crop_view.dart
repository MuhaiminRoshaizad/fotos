import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../domain/crop_box.dart';

/// The whole picture with the crop box over it: drag a corner or a side to
/// resize it, or inside it to move it. Outside the box is dimmed, and a
/// thirds grid shows while a finger is down. Under it, the size the video
/// will be saved at.
class CropView extends StatefulWidget {
  const CropView({
    super.key,
    required this.controller,
    required this.box,
    required this.shape,
    required this.onChanged,
  });

  final VideoPlayerController controller;
  final CropBox box;
  final CropShape shape;
  final ValueChanged<CropBox> onChanged;

  @override
  State<CropView> createState() => _CropViewState();
}

class _CropViewState extends State<CropView> {
  /// How far outside the box a finger still takes hold of it, and how close
  /// to a side it takes the side rather than the inside.
  static const double _reach = 24;
  static const EdgeInsets _margin = EdgeInsets.fromLTRB(20, 12, 20, 44);

  CropGrip? _grip;
  CropBox _from = CropBox.whole;
  Offset _moved = Offset.zero;

  double get _aspect => widget.controller.value.aspectRatio;

  CropGrip? _gripAt(Offset p, Rect box) {
    if (!box.inflate(_reach).contains(p)) return null;
    final bool w = p.dx < box.left + _reach;
    final bool e = !w && p.dx > box.right - _reach;
    final bool n = p.dy < box.top + _reach;
    final bool s = !n && p.dy > box.bottom - _reach;
    if (n && w) return CropGrip.nw;
    if (n && e) return CropGrip.ne;
    if (s && w) return CropGrip.sw;
    if (s && e) return CropGrip.se;
    // With a shape held the sides can't move alone; the box moves instead.
    if (widget.shape.ratio(_aspect) == null) {
      if (n) return CropGrip.n;
      if (s) return CropGrip.s;
      if (w) return CropGrip.w;
      if (e) return CropGrip.e;
    }
    return CropGrip.move;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final Rect area = _margin.deflateRect(Offset.zero & c.biggest);
        final Rect frame = _fit(area, _aspect);
        final Rect r = widget.box.rect;
        final Rect box = Rect.fromLTRB(
          frame.left + r.left * frame.width,
          frame.top + r.top * frame.height,
          frame.left + r.right * frame.width,
          frame.top + r.bottom * frame.height,
        );
        return Semantics(
          label: 'Crop box. Pick a shape below to set it without dragging.',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (DragStartDetails d) {
              final CropGrip? g = _gripAt(d.localPosition, box);
              if (g == null) return;
              setState(() {
                _grip = g;
                _from = widget.box;
                _moved = Offset.zero;
              });
            },
            onPanUpdate: (DragUpdateDetails d) {
              final CropGrip? g = _grip;
              if (g == null) return;
              // From where the drag began, so rounding never adds up.
              _moved += d.delta;
              widget.onChanged(
                _from.drag(
                  g,
                  Offset(_moved.dx / frame.width, _moved.dy / frame.height),
                  aspect: _aspect,
                  ratio: widget.shape.ratio(_aspect),
                ),
              );
            },
            onPanEnd: (_) => setState(() => _grip = null),
            onPanCancel: () => setState(() => _grip = null),
            child: Stack(
              children: <Widget>[
                Positioned.fromRect(
                  rect: frame,
                  child: VideoPlayer(widget.controller),
                ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CropPainter(
                      frame: frame,
                      box: box,
                      grid: _grip != null,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: frame.bottom + 10,
                  child: Center(child: _SizeBadge(_savedSize())),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The size the cropped video is saved at, in even pixels as Android
  /// rounds it (VideoCutter.cropOf).
  String _savedSize() {
    final Size v = widget.controller.value.size;
    int even(double f, double side) => (f * side / 2).round() * 2;
    final Rect r = widget.box.rect;
    final int w = even(r.right, v.width) - even(r.left, v.width);
    final int h = even(r.bottom, v.height) - even(r.top, v.height);
    return '$w × $h';
  }
}

/// The largest rect of [aspect] inside [area], centred.
Rect _fit(Rect area, double aspect) {
  double w = area.width;
  double h = w / aspect;
  if (h > area.height) {
    h = area.height;
    w = h * aspect;
  }
  return Rect.fromCenter(center: area.center, width: w, height: h);
}

class _SizeBadge extends StatelessWidget {
  const _SizeBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xCC1C1C1E),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.frame,
    required this.box,
    required this.grid,
  });

  final Rect frame;
  final Rect box;
  final bool grid;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(frame)
        ..addRect(box),
      Paint()..color = const Color(0xA6000000),
    );
    final Paint line = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(box, line);
    if (grid) {
      final Paint thin = Paint()
        ..color = const Color(0x80FFFFFF)
        ..strokeWidth = 0.5;
      for (int i = 1; i < 3; i++) {
        final double x = box.left + box.width * i / 3;
        final double y = box.top + box.height * i / 3;
        canvas.drawLine(Offset(x, box.top), Offset(x, box.bottom), thin);
        canvas.drawLine(Offset(box.left, y), Offset(box.right, y), thin);
      }
    }
    // Thick corners, drawn just outside the box so they never cover it.
    const double arm = 20;
    const double t = 3;
    final Paint corner = Paint()
      ..color = Colors.white
      ..strokeWidth = t
      ..strokeCap = StrokeCap.square;
    final Rect o = box.inflate(t / 2);
    for (final (Offset p, double sx, double sy) in <(Offset, double, double)>[
      (o.topLeft, 1, 1),
      (o.topRight, -1, 1),
      (o.bottomLeft, 1, -1),
      (o.bottomRight, -1, -1),
    ]) {
      canvas.drawLine(p, p + Offset(arm * sx, 0), corner);
      canvas.drawLine(p, p + Offset(0, arm * sy), corner);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.frame != frame || old.box != box || old.grid != grid;
}

/// The video as it will be saved: only the part inside [box], filling the
/// space it is given at the cropped shape.
class CroppedVideo extends StatelessWidget {
  const CroppedVideo({super.key, required this.controller, required this.box});

  final VideoPlayerController controller;
  final CropBox box;

  @override
  Widget build(BuildContext context) {
    final Rect r = box.rect;
    return AspectRatio(
      aspectRatio: controller.value.aspectRatio * r.width / r.height,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final double w = c.maxWidth / r.width;
          final double h = c.maxHeight / r.height;
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: w,
              maxWidth: w,
              minHeight: h,
              maxHeight: h,
              child: Transform.translate(
                offset: Offset(-r.left * w, -r.top * h),
                child: VideoPlayer(controller),
              ),
            ),
          );
        },
      ),
    );
  }
}
