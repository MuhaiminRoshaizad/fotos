import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_actions.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/features/albums/data/galleries.dart';
import 'package:fotos/features/albums/presentation/album_sheets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

/// Records each favourite change.
class _Favourites extends FakeMediaRepository {
  final List<(List<String>, bool)> calls = <(List<String>, bool)>[];

  @override
  Future<bool> setFavourite(List<AssetEntity> items, bool favourite) async {
    calls.add((items.map((AssetEntity e) => e.id).toList(), favourite));
    return true;
  }
}

AssetEntity _photo(String id, {bool favourite = false}) =>
    AssetEntity(id: id, typeInt: 1, width: 1, height: 1, isFavorite: favourite);

/// A button that runs [run] with a context and ref under [c].
Future<void> _press(
  WidgetTester tester,
  ProviderContainer c,
  Future<void> Function(BuildContext, WidgetRef) run,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) => Center(
              child: TextButton(
                onPressed: () => run(context, ref),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await _realTime(tester);
}

/// Saved preferences finish in real time, not on the test clock.
Future<void> _realTime(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('unfavouriting a selection can be undone', (
    WidgetTester tester,
  ) async {
    final _Favourites repo = _Favourites();
    final ProviderContainer c = ProviderContainer(
      overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    await _press(
      tester,
      c,
      (BuildContext context, WidgetRef ref) =>
          ref.read(mediaActionsProvider).setFavourite(context, <AssetEntity>[
            _photo('a', favourite: true),
            _photo('b', favourite: true),
          ], false),
    );
    expect(find.text('Removed 2 items from Favourites'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$1, <String>['a', 'b']);
    expect(repo.calls.last.$2, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('Undo on favouriting leaves the ones that already were', (
    WidgetTester tester,
  ) async {
    final _Favourites repo = _Favourites();
    final ProviderContainer c = ProviderContainer(
      overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    await _press(
      tester,
      c,
      (BuildContext context, WidgetRef ref) =>
          ref.read(mediaActionsProvider).setFavourite(context, <AssetEntity>[
            _photo('a', favourite: true),
            _photo('b'),
          ], true),
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$1, <String>['b']);
    expect(repo.calls.last.$2, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('taking an album out of its gallery can be undone', (
    WidgetTester tester,
  ) async {
    final Album travel = Album(
      id: '1',
      name: 'Travel',
      count: 3,
      path: AssetPathEntity(id: '1', name: 'Travel'),
    );
    final ProviderContainer c = ProviderContainer(
      overrides: [
        mediaRepositoryProvider.overrideWithValue(
          FakeMediaRepository()..albumList = <Album>[travel],
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.read(galleriesProvider.future);
      await c.read(galleriesProvider.notifier).create('Trips', <String>['1']);
    });
    await _press(
      tester,
      c,
      (BuildContext context, WidgetRef ref) async =>
          runAlbumOption(context, ref, travel, AlbumOption.gallery),
    );
    expect(find.text('Removed Travel from Trips'), findsOneWidget);
    expect(galleryOf(c.read(galleriesProvider).value!, '1'), isNull);
    await tester.tap(find.text('Undo'));
    await _realTime(tester);
    expect(galleryOf(c.read(galleriesProvider).value!, '1')?.name, 'Trips');
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
