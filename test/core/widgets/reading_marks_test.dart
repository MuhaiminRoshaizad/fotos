import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/reading_progress.dart';
import 'package:fotos/core/widgets/reading_marks.dart';

ChapterProgress _at(int page, int total, {bool read = false}) =>
    ChapterProgress(page: page, total: total, read: read, at: DateTime(2026));

Future<void> _pump(WidgetTester tester, ChapterProgress? p) =>
    tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 120,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[ReadingMarks(progress: p)],
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('a finished chapter shows a tick and no bar', (
    WidgetTester tester,
  ) async {
    await _pump(tester, _at(19, 20, read: true));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
    expect(find.byKey(ReadingMarks.barKey), findsNothing);
  });

  testWidgets('a started chapter shows a bar as long as the part read', (
    WidgetTester tester,
  ) async {
    await _pump(tester, _at(4, 20));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsNothing);
    final double track = tester
        .getSize(find.byKey(ReadingMarks.trackKey))
        .width;
    final double bar = tester.getSize(find.byKey(ReadingMarks.barKey)).width;
    expect(bar / track, closeTo(5 / 20, 0.01));
  });

  testWidgets('an unopened chapter shows nothing', (WidgetTester tester) async {
    await _pump(tester, null);
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsNothing);
    expect(find.byKey(ReadingMarks.trackKey), findsNothing);
  });

  test('the words a screen reader hears for a chapter', () {
    expect(readingLabel(null), '');
    expect(readingLabel(_at(19, 20, read: true)), ', read');
    expect(readingLabel(_at(4, 20)), ', page 5 of 20');
  });
}
