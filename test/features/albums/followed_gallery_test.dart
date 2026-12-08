import 'dart:async';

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

  test('a gallery made by hand from the chapters already inside the folder '
      'takes the folder itself, keeping its name and order', () async {
    final FakeMediaRepository repo = FakeMediaRepository()
      ..albumList = <Album>[
        _album('1', 'comics/album/Haikyuu/Ch 001'),
        _album('2', 'comics/album/Haikyuu/Ch 002'),
        _album('3', 'comics/album/Haikyuu/Ch 003'),
      ];
    final ProviderContainer c = ProviderContainer(
      overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    c.listen(albumsProvider, (_, _) {});
    await c.read(galleriesProvider.future);
    final GalleriesNotifier galleries = c.read(galleriesProvider.notifier);
    final String mine = await galleries.create('Haikyu!!', <String>['1', '2']);
    await galleries.setOrder(mine, const AlbumsOrder(AlbumsOrderBy.count));

    final String id = await galleries.follow('Haikyuu', 'comics/album/Haikyuu');
    expect(id, mine);
    final List<Gallery> now = c.read(galleriesProvider).value!;
    expect(now, hasLength(1));
    expect(now.single.name, 'Haikyu!!');
    expect(now.single.folder, 'comics/album/Haikyuu');
    expect(now.single.order.by, AlbumsOrderBy.count);
    expect(now.single.albumIds, <String>['1', '2', '3']);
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

    await c.read(galleriesProvider.notifier).followFolder(<String, String>{
      'comics/album': 'comics/Albums',
    });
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
    // The progress shows its tick for a moment before it closes.
    await tester.pump(const Duration(seconds: 2));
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

  testWidgets("a series folder on a comics shelf offers its page, so its "
      'chapters are never pulled off the shelf', (WidgetTester tester) async {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => '/root'),
        mediaRepositoryProvider.overrideWithValue(
          FakeMediaRepository()
            ..albumList = <Album>[
              _album('1', 'comics/album/Haikyuu/Ch 001'),
              _album('2', 'comics/album/Loose'),
            ],
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.read(galleriesProvider.future);
      await c.read(galleriesProvider.notifier).follow('comics', 'comics/album');
    });
    Future<void> more(String name) async {
      final FileEntry folder = FileEntry(
        path: '/root/comics/album/$name',
        name: name,
        kind: FileKind.folder,
        size: 0,
        modified: DateTime(2026, 12, 7),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            key: ValueKey<String>(name),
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
      // The shelf's albums are read before the sheet opens.
      for (int i = 0; i < 50 && find.text('Rename').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await more('Haikyuu');
    expect(find.text('Open gallery'), findsOneWidget);
    expect(find.text('Make a gallery'), findsNothing);
    // A plain album in the shelf's folder is not a series.
    await more('Loose');
    expect(find.text('Make a gallery'), findsOneWidget);
  });

  testWidgets('taking over a hand-made gallery says so, by its own name', (
    WidgetTester tester,
  ) async {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => '/root'),
        mediaRepositoryProvider.overrideWithValue(
          FakeMediaRepository()
            ..albumList = <Album>[_album('1', 'comics/album/Haikyuu/Ch 001')],
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.read(galleriesProvider.future);
      await c.read(galleriesProvider.notifier).create('Haikyu!!', <String>[
        '1',
      ]);
    });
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
    // The galleries were saved outside the fake clock, so prefs answer late.
    for (int i = 0; i < 50 && find.text('Cancel').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a gallery'));
    for (
      int i = 0;
      i < 50 && find.textContaining('follows').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.read(galleriesProvider).value!.single.name, 'Haikyu!!');
    expect(find.text('Haikyu!! now follows Haikyuu'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('while the albums reload, Make a gallery shows its progress, '
      'and says it is done even when the row it came from is gone', (
    WidgetTester tester,
  ) async {
    final _SlowAlbums repo = _SlowAlbums()
      ..albumList = <Album>[_album('1', 'comics/album/Haikyuu/Ch 001')];
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => '/root'),
        mediaRepositoryProvider.overrideWithValue(repo),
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
    final ValueNotifier<bool> rowShown = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: rowShown,
              builder: (_, bool shown, _) => shown
                  ? Consumer(
                      builder: (BuildContext context, WidgetRef ref, _) {
                        ref.watch(storageRootProvider);
                        return TextButton(
                          onPressed: () =>
                              showEntryActions(context, ref, folder),
                          child: const Text('More'),
                        );
                      },
                    )
                  : const SizedBox(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a gallery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Setting up the gallery'), findsOneWidget);

    // The folder list reloads after a move, so the row is built anew.
    rowShown.value = false;
    await tester.pump();
    repo.gate.complete();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Made the gallery Haikyuu'), findsOneWidget);
    expect(find.text('Setting up the gallery'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}

/// Albums that stay loading until [gate] opens, as they do while the
/// phone is still taking in a large move.
class _SlowAlbums extends FakeMediaRepository {
  final Completer<void> gate = Completer<void>();

  @override
  Future<List<Album>> albums() async {
    await gate.future;
    return super.albums();
  }
}
