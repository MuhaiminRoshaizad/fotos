import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/grouping.dart';
import 'package:fotos/core/media/media_grid.dart';
import 'package:photo_manager/photo_manager.dart';

/// A 1x1 grey PNG.
final Uint8List _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNoAAAAggCBd81ytgAAAABJRU5ErkJggg==',
);

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.fluttercandies/photo_manager'),
          (MethodCall call) async => call.method == 'getThumb' ? _pixel : null,
        );
  });

  // An hour-long video and a photo: the widest length badge there is.
  final List<AssetEntity> items = <AssetEntity>[
    AssetEntity(id: 'v', typeInt: 2, width: 1920, height: 1080, duration: 3725),
    AssetEntity(id: 'p', typeInt: 1, width: 4000, height: 3000),
  ];

  Future<void> open(WidgetTester tester, {Map<String, int>? sizes}) async {
    // A Pixel 9 Pro's width, where the grid shows four tiles a row.
    tester.view.physicalSize = const Size(412, 915) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MediaGrid(
              items: items,
              level: GridLevel.all,
              heroPrefix: 'album',
              onOpen: (_, _) {},
              grouped: false,
              sizes: sizes,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('sorted by size, each tile shows its size above the video '
      'length, both inside the tile', (WidgetTester tester) async {
    await open(
      tester,
      sizes: const <String, int>{'v': 1400000000, 'p': 4200000},
    );
    expect(find.text('4.2 MB'), findsOneWidget);
    final Rect size = tester.getRect(find.text('1.4 GB'));
    final Rect length = tester.getRect(find.text('1:02:05'));
    expect(size.bottom, lessThanOrEqualTo(length.top));
    final Rect tile = tester.getRect(find.byKey(const ValueKey<String>('v')));
    expect(tile.contains(size.topLeft), isTrue);
    expect(tile.contains(length.bottomRight), isTrue);
    // Let the grid finish its timers before the tree goes.
    await tester.pumpAndSettle();
  });

  testWidgets('a size the library could not give reads as 0 B', (
    WidgetTester tester,
  ) async {
    await open(tester, sizes: const <String, int>{'v': 1400000000});
    expect(find.text('0 B'), findsOneWidget);
  });

  testWidgets('any other order shows no sizes', (WidgetTester tester) async {
    await open(tester);
    expect(find.textContaining('MB'), findsNothing);
    expect(find.textContaining('GB'), findsNothing);
    expect(find.text('1:02:05'), findsOneWidget);
  });
}
