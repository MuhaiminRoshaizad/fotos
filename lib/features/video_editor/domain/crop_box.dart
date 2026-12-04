import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

/// A shape the crop can be held to.
enum CropShape {
  freeform('Freeform'),
  original('Original'),
  square('Square', 1),
  portrait('9:16', 9 / 16),
  fourFive('4:5', 4 / 5),
  wide('16:9', 16 / 9);

  const CropShape(this.label, [this._ratio]);

  final String label;
  final double? _ratio;

  /// Width over height of the cropped picture, for a video [aspect] wide
  /// for its height; null when the shape is free.
  double? ratio(double aspect) => this == original ? aspect : _ratio;
}

/// Where a finger took hold of the crop box: inside it, or a side or a
/// corner, named by compass point (n is the top).
enum CropGrip { move, n, s, e, w, ne, nw, se, sw }

/// The part of the picture an edit keeps, as fractions of the upright
/// video's width and height. The same box applies to every frame.
class CropBox {
  const CropBox(this.rect);

  static const CropBox whole = CropBox(Rect.fromLTWH(0, 0, 1, 1));

  /// The smallest side a crop can have, as a part of the video's shorter
  /// side.
  static const double minSide = 0.1;

  final Rect rect;

  bool get isWhole =>
      rect.left <= _eps &&
      rect.top <= _eps &&
      rect.right >= 1 - _eps &&
      rect.bottom >= 1 - _eps;

  /// The box as Android takes it: left, top, right, bottom.
  List<double> get edges => <double>[
    rect.left,
    rect.top,
    rect.right,
    rect.bottom,
  ];

  /// The largest box of [ratio] (width over height of the picture) that
  /// fits the video, centred where this one is, for a video [aspect] wide
  /// for its height.
  CropBox fit(double ratio, double aspect) {
    double w = aspect;
    double h = aspect / ratio;
    if (h > 1) {
      h = 1;
      w = ratio;
    }
    final Offset c = _toUnits(rect.center, aspect);
    final double x = (c.dx - w / 2).clamp(0, aspect - w);
    final double y = (c.dy - h / 2).clamp(0, 1 - h);
    return _fromUnits(Rect.fromLTWH(x, y, w, h), aspect);
  }

  /// This box after a drag of [delta] (fractions of the video's width and
  /// height) from where [grip] took hold. With a [ratio] the corners keep
  /// that shape and the sides can't be moved on their own.
  CropBox drag(
    CropGrip grip,
    Offset delta, {
    required double aspect,
    double? ratio,
  }) {
    final Rect r = Rect.fromLTRB(
      rect.left * aspect,
      rect.top,
      rect.right * aspect,
      rect.bottom,
    );
    final double dx = delta.dx * aspect;
    final double dy = delta.dy;
    final double min = minSide * math.min(aspect, 1);
    final Rect out = switch (grip) {
      CropGrip.move => r.shift(
        Offset(
          dx.clamp(-r.left, aspect - r.right),
          dy.clamp(-r.top, 1 - r.bottom),
        ),
      ),
      CropGrip.n ||
      CropGrip.s ||
      CropGrip.e ||
      CropGrip.w => ratio != null ? r : _side(r, grip, dx, dy, aspect, min),
      _ => _corner(r, grip, dx, dy, aspect, min, ratio),
    };
    return _fromUnits(out, aspect);
  }

  static Rect _side(
    Rect r,
    CropGrip grip,
    double dx,
    double dy,
    double aspect,
    double min,
  ) => switch (grip) {
    CropGrip.w => Rect.fromLTRB(
      (r.left + dx).clamp(0, r.right - min),
      r.top,
      r.right,
      r.bottom,
    ),
    CropGrip.e => Rect.fromLTRB(
      r.left,
      r.top,
      (r.right + dx).clamp(r.left + min, aspect),
      r.bottom,
    ),
    CropGrip.n => Rect.fromLTRB(
      r.left,
      (r.top + dy).clamp(0, r.bottom - min),
      r.right,
      r.bottom,
    ),
    _ => Rect.fromLTRB(
      r.left,
      r.top,
      r.right,
      (r.bottom + dy).clamp(r.top + min, 1),
    ),
  };

  /// The corner moves; the opposite one stays put.
  static Rect _corner(
    Rect r,
    CropGrip grip,
    double dx,
    double dy,
    double aspect,
    double min,
    double? ratio,
  ) {
    final bool west = grip == CropGrip.nw || grip == CropGrip.sw;
    final bool north = grip == CropGrip.nw || grip == CropGrip.ne;
    final double ax = west ? r.right : r.left;
    final double ay = north ? r.bottom : r.top;
    final double px = (west ? r.left : r.right) + dx;
    final double py = (north ? r.top : r.bottom) + dy;
    final double roomW = west ? ax : aspect - ax;
    final double roomH = north ? ay : 1 - ay;
    // Measured away from the fixed corner, so a finger dragged past it
    // stops the box at its smallest instead of flipping it over.
    double w = (west ? ax - px : px - ax).clamp(min, roomW);
    double h = (north ? ay - py : py - ay).clamp(min, roomH);
    if (ratio != null) {
      w = math.min(math.max(w, h * ratio), math.min(roomW, roomH * ratio));
      h = w / ratio;
    }
    return Rect.fromLTWH(west ? ax - w : ax, north ? ay - h : ay, w, h);
  }

  static Offset _toUnits(Offset p, double aspect) =>
      Offset(p.dx * aspect, p.dy);

  static CropBox _fromUnits(Rect r, double aspect) => CropBox(
    Rect.fromLTRB(r.left / aspect, r.top, r.right / aspect, r.bottom),
  );

  static const double _eps = 1e-6;

  @override
  bool operator ==(Object other) => other is CropBox && other.rect == rect;

  @override
  int get hashCode => rect.hashCode;
}
