import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/widgets/lift_menu.dart';

void main() {
  setUp(() {
    // The menu opens with a long-press vibration.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  Future<List<String?>> open(WidgetTester tester) async {
    final List<String?> results = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async => results.add(
                await showLiftMenu<String>(
                  context,
                  from: const Rect.fromLTWH(10, 100, 120, 120),
                  aspectRatio: 4 / 3,
                  preview: const ColoredBox(
                    key: Key('preview'),
                    color: Colors.teal,
                  ),
                  actions: const <LiftAction<String>>[
                    LiftAction<String>(
                      'share',
                      'Share',
                      CupertinoIcons.square_arrow_up,
                    ),
                    LiftAction<String>(
                      'delete',
                      'Delete',
                      CupertinoIcons.trash,
                      destructive: true,
                    ),
                  ],
                ),
              ),
              child: const Text('hold'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('hold'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('the preview settles at its own shape with the menu under it', (
    WidgetTester tester,
  ) async {
    await open(tester);

    final Rect preview = tester.getRect(find.byKey(const Key('preview')));
    expect(preview.width / preview.height, closeTo(4 / 3, 0.01));
    expect(preview.width, greaterThan(120));
    expect(
      tester.getTopLeft(find.text('Share')).dy,
      greaterThan(preview.bottom),
    );
    expect(
      tester.getBottomLeft(find.text('Delete')).dy,
      lessThan(tester.getSize(find.byType(MaterialApp)).height),
    );
  });

  testWidgets('choosing a row returns its value', (WidgetTester tester) async {
    final List<String?> results = await open(tester);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(results, <String?>['delete']);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('a tap outside dismisses with nothing chosen', (
    WidgetTester tester,
  ) async {
    final List<String?> results = await open(tester);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(results, <String?>[null]);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('a chapter album held near the bottom, with all eight rows, '
      'fits above the navigation bar', (WidgetTester tester) async {
    const double dpr = 2.625;
    tester.view.physicalSize = const Size(412 * dpr, 915 * dpr);
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = const FakeViewPadding(bottom: 48 * dpr);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48 * dpr);
    addTearDown(tester.view.reset);
    const List<String> rows = <String>[
      'Select',
      'Pin to top',
      'Rename',
      'Add to gallery',
      'Change cover',
      'Sort',
      'Mark as read',
      'Delete album',
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showLiftMenu<String>(
                context,
                from: const Rect.fromLTWH(212, 640, 180, 180),
                aspectRatio: 1,
                preview: const ColoredBox(color: Colors.teal),
                actions: <LiftAction<String>>[
                  for (final String r in rows)
                    LiftAction<String>(r, r, CupertinoIcons.circle),
                ],
              ),
              child: const Text('hold'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('hold'));
    await tester.pumpAndSettle();
    const double barTop = 915 - 48;
    expect(tester.getTopLeft(find.text('Select')).dy, greaterThan(0));
    expect(
      tester.getBottomLeft(find.text('Delete album')).dy,
      lessThan(barTop),
    );
  });
}
