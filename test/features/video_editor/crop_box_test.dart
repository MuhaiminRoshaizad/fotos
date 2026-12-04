import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/features/video_editor/domain/crop_box.dart';

/// A 3840 x 2160 video: 16:9.
const double wide = 16 / 9;

Matcher near(Rect r) => isA<CropBox>().having(
  (CropBox b) => <double>[b.rect.left, b.rect.top, b.rect.right, b.rect.bottom],
  'edges',
  pairwiseCompare(
    <double>[r.left, r.top, r.right, r.bottom],
    (double a, double b) => (a - b).abs() < 1e-9,
    'within 1e-9 of',
  ),
);

void main() {
  test('the whole picture is no crop', () {
    expect(CropBox.whole.isWhole, isTrue);
    expect(
      CropBox.whole
          .drag(CropGrip.se, const Offset(-0.25, 0), aspect: wide)
          .isWhole,
      isFalse,
    );
  });

  test('a free corner moves on its own, the opposite one stays', () {
    final CropBox b = CropBox.whole.drag(
      CropGrip.se,
      const Offset(-0.25, -0.5),
      aspect: wide,
    );
    expect(b, near(const Rect.fromLTRB(0, 0, 0.75, 0.5)));
    final CropBox c = b.drag(
      CropGrip.nw,
      const Offset(0.25, 0.1),
      aspect: wide,
    );
    expect(c, near(const Rect.fromLTRB(0.25, 0.1, 0.75, 0.5)));
  });

  test('a side moves only its own edge, and stops at the frame', () {
    final CropBox b = CropBox.whole.drag(
      CropGrip.w,
      const Offset(0.3, 0.2),
      aspect: wide,
    );
    expect(b, near(const Rect.fromLTRB(0.3, 0, 1, 1)));
    expect(
      b.drag(CropGrip.w, const Offset(-0.9, 0), aspect: wide),
      near(const Rect.fromLTRB(0, 0, 1, 1)),
    );
  });

  test('the box moves without leaving the picture', () {
    const CropBox b = CropBox(Rect.fromLTRB(0.2, 0.2, 0.6, 0.6));
    expect(
      b.drag(CropGrip.move, const Offset(0.9, -0.5), aspect: wide),
      near(const Rect.fromLTRB(0.6, 0, 1, 0.4)),
    );
  });

  test('it never shrinks below a tenth of the shorter side', () {
    final CropBox b = CropBox.whole.drag(
      CropGrip.se,
      const Offset(-2, -2),
      aspect: wide,
    );
    // A tenth of the height, which is the shorter side here.
    expect(b.rect.height, closeTo(0.1, 1e-9));
    expect(b.rect.width * wide, closeTo(0.1, 1e-9));
  });

  test('a shape fits the largest box of it around the centre', () {
    final CropBox square = CropBox.whole.fit(1, wide);
    // 2160 x 2160 in the middle of 3840 x 2160.
    expect(square.rect.width * 3840, closeTo(2160, 1e-6));
    expect(square.rect.height, closeTo(1, 1e-9));
    expect(square.rect.center.dx, closeTo(0.5, 1e-9));

    final CropBox tall = CropBox.whole.fit(9 / 16, wide);
    expect(tall.rect.width * 3840, closeTo(1215, 1));
  });

  test('a fitted shape near an edge slides in to stay inside', () {
    const CropBox corner = CropBox(Rect.fromLTRB(0.8, 0, 1, 0.3));
    final CropBox b = corner.fit(1, wide);
    expect(b.rect.right, closeTo(1, 1e-9));
    expect(b.rect.left, greaterThanOrEqualTo(0));
  });

  test('a held shape keeps its ratio as a corner moves, and its sides '
      'stay still', () {
    final CropBox square = CropBox.whole.fit(1, wide);
    final CropBox b = square.drag(
      CropGrip.se,
      const Offset(-0.1, -0.4),
      aspect: wide,
      ratio: 1,
    );
    expect(b.rect.width * wide / b.rect.height, closeTo(1, 1e-9));
    expect(b.rect.topLeft, square.rect.topLeft);
    expect(
      square.drag(CropGrip.e, const Offset(-0.2, 0), aspect: wide, ratio: 1),
      square,
    );
  });

  test('a held shape stops where either side meets the frame', () {
    const CropBox b = CropBox(Rect.fromLTRB(0, 0, 0.3, 0.3));
    final CropBox grown = b.drag(
      CropGrip.se,
      const Offset(2, 2),
      aspect: wide,
      ratio: 1,
    );
    expect(grown.rect.bottom, closeTo(1, 1e-9));
    expect(grown.rect.width * wide, closeTo(1, 1e-9));
  });

  test('shapes give their ratio; Original takes the video\'s', () {
    expect(CropShape.freeform.ratio(wide), isNull);
    expect(CropShape.original.ratio(wide), wide);
    expect(CropShape.portrait.ratio(wide), 9 / 16);
    expect(CropBox.whole.edges, <double>[0, 0, 1, 1]);
  });
}
