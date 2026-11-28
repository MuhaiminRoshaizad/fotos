import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/theme/app_theme.dart';
import 'package:fotos/features/library/presentation/library_screen.dart';

import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

Widget _app(
  FakeMediaRepository repo, {
  LibraryKind kind = LibraryKind.photos,
}) => ProviderScope(
  retry: (_, _) => null,
  overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
  child: MaterialApp(
    theme: buildAppTheme(Brightness.light),
    home: LibraryScreen(kind: kind),
  ),
);

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  group('Sort', () {
    // Newest first: a, b, c. By size: b, c, a.
    final List<AssetEntity> photos = <AssetEntity>[
      fakeAsset('a', date: DateTime(2026, 11, 3)),
      fakeAsset('b', date: DateTime(2026, 11, 2)),
      fakeAsset('c', date: DateTime(2026, 11, 1)),
    ];
    FakeMediaRepository repo() => FakeMediaRepository(
      items: photos,
      fileSizes: const <String, int>{'a': 900000, 'b': 18000000, 'c': 4200000},
    );
    List<String> onScreen(WidgetTester tester) {
      final List<String> ids = <String>['a', 'b', 'c'];
      ids.sort((String x, String y) {
        final Offset p = tester.getTopLeft(find.byKey(ValueKey<String>(x)));
        final Offset q = tester.getTopLeft(find.byKey(ValueKey<String>(y)));
        return p.dy != q.dy ? p.dy.compareTo(q.dy) : p.dx.compareTo(q.dx);
      });
      return ids;
    }

    testWidgets('the Sort button sits to the right of Select', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app(repo()));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.bySemanticsLabel('Sort')).dx,
        greaterThan(tester.getCenter(find.text('Select')).dx),
      );
    });

    testWidgets('Size puts the largest first, says so under the title, '
        'shows each size and is kept for the next launch', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app(repo()));
      await tester.pumpAndSettle();
      expect(onScreen(tester), <String>['a', 'b', 'c']);

      await tester.tap(find.bySemanticsLabel('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(onScreen(tester), <String>['b', 'c', 'a']);
      expect(find.text('3 photos · Largest first'), findsOneWidget);
      expect(find.text('18 MB'), findsOneWidget);
      expect(find.text('900 KB'), findsOneWidget);
      expect(find.bySemanticsLabel('Sort, changed'), findsOneWidget);

      // A fresh start reads the saved order back.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(repo()));
      await tester.pumpAndSettle();
      expect(onScreen(tester), <String>['b', 'c', 'a']);
    });

    testWidgets('Photos offer no Length; Videos do', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app(repo()));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Sort'));
      await tester.pumpAndSettle();
      expect(find.text('Size'), findsOneWidget);
      expect(find.text('Length'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(
          FakeMediaRepository(
            items: <AssetEntity>[fakeAsset('v', video: true)],
          ),
          kind: LibraryKind.videos,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Sort'));
      await tester.pumpAndSettle();
      expect(find.text('Length'), findsOneWidget);
    });
  });

  testWidgets('denied access explains and asks, then offers settings', (
    WidgetTester tester,
  ) async {
    final FakeMediaRepository repo = FakeMediaRepository(
      accessState: MediaAccess.denied,
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('Let fotos show your photos'), findsOneWidget);

    await tester.tap(find.text('Allow access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open settings'));
    expect(repo.settingsOpened, 1);
  });

  testWidgets('granting access on request shows the library', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _app(
        FakeMediaRepository(
          accessState: MediaAccess.denied,
          grantOnRequest: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow access'));
    await tester.pumpAndSettle();
    expect(find.text('No photos yet'), findsOneWidget);
  });

  testWidgets('limited access shows the banner over the grid', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _app(FakeMediaRepository(accessState: MediaAccess.limited)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Allow all photos'), findsOneWidget);
    expect(find.text('Pick more'), findsOneWidget);
  });

  testWidgets('a failed load shows an error with retry', (
    WidgetTester tester,
  ) async {
    final FakeMediaRepository repo = FakeMediaRepository(failLoads: true);
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('Couldn\'t load your photos'), findsOneWidget);

    repo.failLoads = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No photos yet'), findsOneWidget);
  });

  testWidgets('Select enters select mode; Done leaves it', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _app(
        FakeMediaRepository(
          items: <AssetEntity>[fakeAsset('a'), fakeAsset('b')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 photos'), findsOneWidget);

    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('Select items'), findsOneWidget);
    // The bar button hugs its label instead of covering the bar's title.
    final Size selectAll = tester.getSize(
      find
          .ancestor(
            of: find.text('Select all'),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(selectAll.width, lessThan(200));

    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('2 selected'), findsNothing);
  });
}
