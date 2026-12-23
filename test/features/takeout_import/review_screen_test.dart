import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/platform/native_channel.dart';
import 'package:fotos/features/takeout_import/data/takeout_repository.dart';
import 'package:fotos/features/takeout_import/domain/takeout_models.dart';
import 'package:fotos/features/takeout_import/presentation/review_screen.dart';

/// Records what the card decided instead of asking Android.
class _Resolving extends TakeoutRepository {
  _Resolving() : super(const NativeChannel());
  final List<bool> kept = <bool>[];

  @override
  Future<void> resolve(ReviewItem item, {required bool keepTakeout}) async =>
      kept.add(keepTakeout);
}

void main() {
  testWidgets('a card with a phone copy has its final shape before the copy '
      'has been looked up', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewsProvider.overrideWith(
            (Ref ref) async => const <ReviewItem>[
              ReviewItem(
                id: 'a',
                path: '/staged/a.mp4',
                name: 'a.mp4',
                video: true,
                size: 10,
                reason: ReviewReason.name,
                phoneId: '42',
              ),
            ],
          ),
        ],
        // Pushed over a first page: the back button needs somewhere to go.
        child: MaterialApp(
          initialRoute: '/review',
          routes: <String, WidgetBuilder>{
            '/': (_) => const SizedBox(),
            '/review': (_) => const ReviewScreen(),
          },
        ),
      ),
    );
    // The list has arrived; the phone copy's lookup has not.
    await tester.pump();
    await tester.pump();

    // Two columns and the three paired choices from the first frame. A
    // card that reshaped itself when the lookup landed changed the list's
    // length under the scroll position.
    final double screen = tester.getSize(find.byType(MaterialApp)).width;
    expect(find.text('On the phone'), findsOneWidget);
    expect(
      tester.getSize(find.text('From Takeout')).width,
      lessThan(screen / 2),
    );
    expect(find.text('Keep both'), findsOneWidget);
    expect(find.text('Import it'), findsNothing);

    final double before = tester.getSize(find.byType(Card)).height;
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Card)).height, before);
  });

  testWidgets('Discard asks first, since the Takeout copy is gone for good', (
    WidgetTester tester,
  ) async {
    final _Resolving repo = _Resolving();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          takeoutRepositoryProvider.overrideWithValue(repo),
          // A decided item leaves the list, as it does natively.
          reviewsProvider.overrideWith(
            (Ref ref) async => repo.kept.isNotEmpty
                ? const <ReviewItem>[]
                : const <ReviewItem>[
                    ReviewItem(
                      id: 'm',
                      path: '/staged/PXL_1.mp4',
                      name: 'PXL_1.mp4',
                      video: true,
                      size: 10,
                      reason: ReviewReason.motion,
                    ),
                  ],
          ),
        ],
        child: MaterialApp(
          initialRoute: '/review',
          routes: <String, WidgetBuilder>{
            '/': (_) => const SizedBox(),
            '/review': (_) => const ReviewScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Discard PXL_1.mp4?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.kept, isEmpty);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.kept, <bool>[false]);
    expect(find.text('Discarded PXL_1.mp4'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });
}
