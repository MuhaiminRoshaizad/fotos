import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/features/albums/presentation/continue_reading.dart';

void main() {
  testWidgets('the card names the chapter and page, and opens it on a tap', (
    WidgetTester tester,
  ) async {
    int opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContinueCard(
            chapter: 'Ch 038',
            page: 11,
            total: 20,
            cover: null,
            onTap: () => opened++,
          ),
        ),
      ),
    );
    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.text('Ch 038 · page 12 of 20'), findsOneWidget);
    await tester.tap(find.text('Continue reading'));
    expect(opened, 1);
  });
}
