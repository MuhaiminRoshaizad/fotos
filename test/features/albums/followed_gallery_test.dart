import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/theme/app_theme.dart';
import 'package:fotos/features/albums/data/album_prefs.dart';
import 'package:fotos/features/albums/data/galleries.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:fotos/features/files/presentation/file_actions.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

/// The album of the folder at [rel] inside storage, as MediaStore gives it.
Album _album(String id, String rel) => Album(
  id: id,
  name: rel.split('/').last,
  count: 1,
  path: AssetPathEntity(id: id, name: rel.split('/').last),
  cover: AssetEntity(
    id: 'c$id',
    typeInt: 1,
    width: 1,
    height: 1,
    relativePath: '$rel/',
  ),
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('every album inside the followed folder joins, deeper ones too, and '
      'leaves the gallery it was in', () {
    const List<Gallery> before = <Gallery>[
      Gallery(id: 'gallery:1', name: 'Old', albumIds: <String>['1']),
      Gallery(
        id: 'gallery:2',
        name: 'Haikyuu',
        albumIds: <String>[],
        folder: 'comics/album/Haikyuu',
      ),
    ];
    final List<Gallery> after = adoptFollowed(before, <Album>[
      _album('1', 'comics/album/Haikyuu/Ch 001'),
      _album('2', 'comics/album/Haikyuu/Extras/Ch 0.5'),
      _album('3', 'comics/album/Haikyuu 2/Ch 001'),
      _album('4', 'DCIM/Camera'),
    ]);
    expect(after[0].albumIds, isEmpty);
    expect(after[1].albumIds, <String>['1', '2']);
    expect(adoptFollowed(after, <Album>[]), same(after));
  });

  test('a new chapter joins its series the next time the albums are read, '
      'and the gallery follows its folder through a rename', () async {
    final FakeMediaRepository repo = FakeMediaRepository()
      ..albumList = <Album>[_album('1', 'comics/album/Haikyuu/Ch 001')];
    final ProviderContainer c = ProviderContainer(
      overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    c.listen(albumsProvider, (_, _) {});
    await c.read(albumsProvider.future);
    await c.read(galleriesProvider.future);

    final String id = await c
        .read(galleriesProvider.notifier)
        .follow('Haikyuu', 'comics/album/Haikyuu');
    Gallery gallery() =>
        c.read(galleriesProvider).value!.firstWhere((Gallery g) => g.id == id);
    expect(gallery().albumIds, <String>['1']);
    expect(gallery().order.by, AlbumsOrderBy.name);

    repo.albumList = <Album>[
      ...repo.albumList,
      _album('2', 'comics/album/Haikyuu/Ch 002'),
    ];
    c.invalidate(albumsProvider);
    await c.read(albumsProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(gallery().albumIds, <String>['1', '2']);

    await c
        .read(galleriesProvider.notifier)
        .followFolder('comics/album', 'comics/Albums');
    expect(gallery().folder, 'comics/Albums/Haikyuu');
  });

  testWidgets('a folder in Files can be made into a gallery, then opened', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => '/root'),
        mediaRepositoryProvider.overrideWithValue(FakeMediaRepository()),
      ],
    );
    addTearDown(c.dispose);
    final FileEntry folder = FileEntry(
      path: '/root/comics/album/Haikyuu',
      name: 'Haikyuu',
      kind: FileKind.folder,
      size: 0,
      modified: DateTime(2026, 12, 7),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              ref.watch(storageRootProvider);
              return Scaffold(
                body: TextButton(
                  onPressed: () => showEntryActions(context, ref, folder),
                  child: const Text('More'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Open gallery'), findsNothing);
    await tester.tap(find.text('Make a gallery'));
    await tester.pumpAndSettle();
    final List<Gallery> made = c.read(galleriesProvider).value!;
    expect(made.single.name, 'Haikyuu');
    expect(made.single.folder, 'comics/album/Haikyuu');
    expect(find.text('Made the gallery Haikyuu'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Make a gallery'), findsNothing);
    expect(find.text('Open gallery'), findsOneWidget);
  });
}
