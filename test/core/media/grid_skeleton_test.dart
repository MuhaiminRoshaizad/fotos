import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/grid_skeleton.dart';
import 'package:fotos/core/media/grouping.dart';

void main() {
  testWidgets('the first row of tiles sits right under the heading, '
      'as in the loaded grid, even under a status bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            padding: EdgeInsets.only(top: 52, bottom: 48),
          ),
          child: const Scaffold(body: GridSkeleton(level: GridLevel.all)),
        ),
      ),
    );
    final Finder tiles = find.descendant(
      of: find.byType(GridView),
      matching: find.byType(ColoredBox),
    );
    // The loaded grid's month heading is 44 high.
    expect(tester.getTopLeft(tiles.first).dy, 44);
  });
}
