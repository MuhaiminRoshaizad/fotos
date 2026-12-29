import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/features/viewer/presentation/skip_taps.dart';

void main() {
  late List<String> log;
  late SkipTaps taps;

  setUp(() {
    log = <String>[];
    taps = SkipTaps(
      onSkip: (int side) => log.add('skip $side'),
      onPlayToggle: () => log.add('play'),
      onSingleTap: () => log.add('tap'),
    );
  });

  testWidgets('every tap after the first double tap skips at once', (
    WidgetTester tester,
  ) async {
    for (int i = 0; i < 6; i++) {
      taps.tap(1);
      // Each skip must land on the tap itself, not after a wait.
      if (i > 0) expect(log, List<String>.filled(i, 'skip 1'));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(taps.count, 5);
    await tester.pump(const Duration(seconds: 2));
    expect(log, List<String>.filled(5, 'skip 1'));
    expect(taps.side, 0);
  });

  testWidgets('one tap shows or hides the controls after the double-tap wait', (
    WidgetTester tester,
  ) async {
    taps.tap(1);
    await tester.pump(const Duration(milliseconds: 200));
    expect(log, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(log, <String>['tap']);
  });

  testWidgets('a double tap in the middle plays or pauses', (
    WidgetTester tester,
  ) async {
    taps.tap(0);
    await tester.pump(const Duration(milliseconds: 120));
    taps.tap(0);
    await tester.pump(const Duration(seconds: 1));
    expect(log, <String>['play']);
  });

  testWidgets('a pause ends the streak, and the other side starts afresh', (
    WidgetTester tester,
  ) async {
    taps
      ..tap(1)
      ..tap(1);
    await tester.pump(const Duration(seconds: 1));
    taps.tap(1);
    await tester.pump(const Duration(seconds: 1));
    expect(log, <String>['skip 1', 'tap']);
    taps
      ..tap(-1)
      ..tap(-1)
      ..tap(1);
    await tester.pump(const Duration(seconds: 1));
    expect(log, <String>['skip 1', 'tap', 'skip -1', 'tap']);
  });
}
