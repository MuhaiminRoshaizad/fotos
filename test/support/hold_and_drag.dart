import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';

/// Holds [from] past the long-press delay, then drags to [to] in small
/// steps, as a finger sweeping across items does.
Future<void> holdAndDrag(WidgetTester tester, Finder from, Finder to) async {
  final Offset a = tester.getCenter(from);
  final Offset b = tester.getCenter(to);
  final TestGesture g = await tester.startGesture(a);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  for (int i = 1; i <= 10; i++) {
    await g.moveTo(Offset.lerp(a, b, i / 10)!);
    await tester.pump();
  }
  await g.up();
  await tester.pumpAndSettle();
}
