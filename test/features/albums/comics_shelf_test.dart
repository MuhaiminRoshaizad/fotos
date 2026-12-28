import 'package:flutter/cupertino.dart' show CupertinoNavigationBarBackButton;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/app/app.dart';
import 'package:fotos/core/media/empty_albums.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/media/reading_progress.dart';
import 'package:fotos/features/albums/data/album_prefs.dart';
import 'package:fotos/features/albums/data/galleries.dart';
import 'package:fotos/features/albums/presentation/album_tiles.dart';
import 'package:fotos/features/albums/presentation/albums_providers.dart';
import 'package:fotos/features/viewer/presentation/viewer_screen.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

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

ChapterProgress _at(int t) => ChapterProgress(
  page: 0,
  total: 10,
  read: false,
  at: DateTime.fromMillisecondsSinceEpoch(t),
);

class _NoEmpty extends EmptyAlbumsNotifier {
  @override
  Future<List<String>> build() async => const <String>[];
}

/// The comics shelf, following comics/album.
class _Shelf extends GalleriesNotifier {
  @override
  Future<List<Gallery>> build() async => <Gallery>[
    Gallery(
      id: '${galleryIdPrefix}1',
      name: 'comics',
      albumIds: const <String>['1', '2', '3', '4', '5'],
      order: const AlbumsOrder(AlbumsOrderBy.name),
      folder: 'comics/album',
    ),
  ];
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('a followed folder of series folders is shelved series by series, '
      'with albums sitting in it directly kept apart', () {
    final Shelf shelf = shelve('comics/album', <Album>[
      _album('1', 'comics/album/Haikyuu/Ch 002'),
      _album('2', 'comics/album/Berserk/Ch 001'),
      _album('3', 'comics/album/Haikyuu/Ch 001'),
      _album('4', 'comics/album/Haikyuu/Extras/Ch 0.5'),
      _album('5', 'comics/album/Loose'),
    ]);
    expect(shelf.series.keys, <String>['Berserk', 'Haikyuu']);
    expect(
      <String>[for (final Album a in shelf.series['Haikyuu']!) a.id],
      <String>['1', '3', '4'],
    );
    expect(<String>[for (final Album a in shelf.albums) a.id], <String>['5']);
  });

  test("a gallery following one series's folder has no series of its "
      'own: its chapters stay plain albums', () {
    final Shelf shelf = shelve('comics/album/Haikyuu', <Album>[
      _album('1', 'comics/album/Haikyuu/Ch 001'),
      _album('2', 'comics/album/Haikyuu/Ch 002'),
    ]);
    expect(shelf.series, isEmpty);
    expect(shelf.albums, hasLength(2));
  });

  test('an album inside two followed folders joins only the closer one', () {
    const List<Gallery> before = <Gallery>[
      Gallery(id: 'gallery:1', name: 'comics', folder: 'comics/album'),
      Gallery(id: 'gallery:2', name: 'Haikyuu', folder: 'comics/album/Haikyuu'),
    ];
    final List<Gallery> after = adoptFollowed(before, <Album>[
      _album('1', 'comics/album/Haikyuu/Ch 001'),
      _album('2', 'comics/album/Berserk/Ch 001'),
    ]);
    expect(after[0].albumIds, <String>['2']);
    expect(after[1].albumIds, <String>['1']);
  });

  test(
    'making a gallery of the folder above a followed series moves that '
    'gallery up to it, keeping its name, and the other series join',
    () async {
      final FakeMediaRepository repo = FakeMediaRepository()
        ..albumList = <Album>[
          _album('1', 'comics/album/Haikyuu/Ch 001'),
          _album('2', 'comics/album/Haikyuu/Ch 002'),
          _album('3', 'comics/album/Berserk/Ch 001'),
        ];
      final ProviderContainer c = ProviderContainer(
        overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      c.listen(albumsProvider, (_, _) {});
      await c.read(albumsProvider.future);
      await c.read(galleriesProvider.future);
      final GalleriesNotifier galleries = c.read(galleriesProvider.notifier);
      final String comics = await galleries.follow(
        'Haikyuu',
        'comics/album/Haikyuu',
      );
      await galleries.rename(comics, 'comics');

      expect(await galleries.follow('album', 'comics/album'), comics);
      final Gallery g = c.read(galleriesProvider).value!.single;
      expect(g.name, 'comics');
      expect(g.folder, 'comics/album');
      expect(g.albumIds.toSet(), <String>{'1', '2', '3'});
    },
  );

  test('the shelf continues the series whose chapter was read last', () {
    expect(
      lastSeriesIn(<String, ChapterProgress>{
        'comics/album/Haikyuu/Ch 002': _at(5),
        'comics/album/Berserk/Ch 041': _at(9),
        'comics/album/Berserk': _at(20),
        'elsewhere/Flash/Ch 001': _at(30),
      }, 'comics/album'),
      'comics/album/Berserk',
    );
    expect(lastSeriesIn(const <String, ChapterProgress>{}, 'comics'), isNull);
  });

  testWidgets('the comics gallery is a shelf of series that open to their '
      'chapters, and continues the series read last', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          // Every chapter holds the same ten pages, extracted newest first.
          mediaRepositoryProvider.overrideWithValue(
            FakeMediaRepository(
              items: <AssetEntity>[
                for (int i = 10; i >= 1; i--)
                  AssetEntity(
                    id: 'p$i',
                    typeInt: 1,
                    width: 1,
                    height: 1,
                    title: '${'$i'.padLeft(3, '0')}.jpg',
                  ),
              ],
            ),
          ),
          albumsProvider.overrideWith(
            (Ref ref) async => <Album>[
              _album('1', 'comics/album/Haikyuu/Ch 001'),
              _album('2', 'comics/album/Haikyuu/Ch 002'),
              _album('3', 'comics/album/Berserk/Ch 001'),
              _album('4', 'comics/album/Berserk/Ch 002'),
              _album('5', 'comics/album/Loose'),
            ],
          ),
          emptyAlbumsProvider.overrideWith(_NoEmpty.new),
          galleriesProvider.overrideWith(_Shelf.new),
        ],
        child: const FotosApp(),
      ),
    );
    await tester.pumpAndSettle();
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(FotosApp)),
    );
    // The name the back button shows on the page on top.
    String? backTo() => tester
        .widgetList<CupertinoNavigationBarBackButton>(
          find.byType(CupertinoNavigationBarBackButton),
        )
        .lastOrNull
        ?.previousPageTitle;
    await c.read(readingProgressProvider.notifier).markRead(<String>[
      'comics/album/Haikyuu/Ch 001',
    ]);
    await c
        .read(readingProgressProvider.notifier)
        .seen('comics/album/Berserk/Ch 002', 3, 10);
    await tester.tap(find.bySemanticsLabel('Albums').last);
    await tester.pumpAndSettle();
    expect(find.text('2 series'), findsOneWidget);
    // The cover takes a first chapter of each series and the plain album,
    // then fills up with later chapters instead of leaving squares empty.
    expect(
      <String>[
        for (final Album a
            in tester.widget<GalleryMosaic>(find.byType(GalleryMosaic)).albums)
          a.id,
      ],
      <String>['3', '1', '5', '4'],
    );

    await tester.tap(find.byType(GalleryTile));
    await tester.pumpAndSettle();
    expect(backTo(), 'Albums');
    expect(
      <String>[
        for (final SeriesTile t in tester.widgetList<SeriesTile>(
          find.byType(SeriesTile),
        ))
          t.name,
      ],
      <String>['Berserk', 'Haikyuu'],
    );
    expect(find.text('2 chapters · 1 read'), findsOneWidget);
    expect(find.text('Loose'), findsOneWidget);
    expect(find.text('Ch 001'), findsNothing);
    expect(find.text('Ch 002 · page 4 of 10'), findsOneWidget);

    await tester.tap(find.text('Berserk'));
    await tester.pumpAndSettle();
    expect(find.text('Follows comics › album › Berserk'), findsOneWidget);
    expect(
      <String>[
        for (final AlbumTile t in tester.widgetList<AlbumTile>(
          find.byType(AlbumTile),
        ))
          t.album.name,
      ],
      <String>['Ch 001', 'Ch 002'],
    );
    expect(find.text('Ch 002 · page 4 of 10'), findsOneWidget);
    expect(find.text('Loose'), findsNothing);
    expect(backTo(), 'comics');

    // A chapter opens straight into the reader where it was left, in
    // page order.
    String? reading() {
      final ViewerArgs a = tester
          .widget<ViewerScreen>(find.byType(ViewerScreen))
          .args;
      return a.items[a.index].title;
    }

    Future<void> closeReader() async {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Ch 002'));
    await tester.pumpAndSettle();
    expect(reading(), '004.jpg');
    await closeReader();

    // A finished one moves to Read, and starts again at page 1.
    await c.read(readingProgressProvider.notifier).markRead(<String>[
      'comics/album/Berserk/Ch 001',
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ch 001'));
    await tester.pumpAndSettle();
    expect(reading(), '001.jpg');
    await closeReader();

    // Its pages are a press and hold away, listed by name.
    await tester.longPress(find.text('Ch 001'));
    await tester.pumpAndSettle();
    expect(find.text('Sort'), findsNothing);
    await tester.tap(find.text('Show pages'));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsNothing);
    expect(backTo(), 'Berserk');
  });

  testWidgets('a chapter is covered by its first page by name, not its '
      'newest file, unless a cover was picked; other albums keep their '
      'newest item', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Extracted pages carry no date taken, so the newest file is the one
    // Android added last: the final page. That is what each album's own
    // cover is here, as on the phone.
    Album album(String id, String rel) => Album(
      id: id,
      name: rel.split('/').last,
      count: 10,
      path: AssetPathEntity(id: id, name: rel.split('/').last),
      cover: AssetEntity(
        id: 'newest$id',
        typeInt: 1,
        width: 1,
        height: 1,
        relativePath: '$rel/',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          mediaRepositoryProvider.overrideWithValue(
            FakeMediaRepository(
              items: <AssetEntity>[
                for (int i = 10; i >= 1; i--)
                  AssetEntity(
                    id: 'p$i',
                    typeInt: 1,
                    width: 1,
                    height: 1,
                    title: '${'$i'.padLeft(3, '0')}.png',
                  ),
              ],
            ),
          ),
          albumsProvider.overrideWith(
            (Ref ref) async => <Album>[
              album('1', 'comics/album/Haikyuu/Ch 001'),
              album('2', 'comics/album/Haikyuu/Ch 002'),
              album('6', 'DCIM/Camera'),
            ],
          ),
          assetByIdProvider.overrideWith(
            (Ref ref, String id) async =>
                AssetEntity(id: id, typeInt: 1, width: 1, height: 1),
          ),
          emptyAlbumsProvider.overrideWith(_NoEmpty.new),
          galleriesProvider.overrideWith(_Shelf.new),
        ],
        child: const FotosApp(),
      ),
    );
    await tester.pumpAndSettle();
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(FotosApp)),
    );
    c.listen(albumPrefsProvider, (_, _) {});
    await c.read(albumPrefsProvider.future);
    await c.read(albumPrefsProvider.notifier).setCover('2', 'p5');
    Finder cover(String id) => find.byKey(ValueKey<String>(id));

    await tester.tap(find.bySemanticsLabel('Albums').last);
    await tester.pumpAndSettle();
    expect(cover('newest6'), findsWidgets);
    expect(cover('newest1'), findsNothing);

    await tester.tap(find.byType(GalleryTile));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(SeriesTile), matching: cover('p1')),
      findsOneWidget,
    );

    await tester.tap(find.text('Haikyuu'));
    await tester.pumpAndSettle();
    Finder tile(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(AlbumTile));
    expect(
      find.descendant(of: tile('Ch 001'), matching: cover('p1')),
      findsWidgets,
    );
    expect(
      find.descendant(of: tile('Ch 002'), matching: cover('p5')),
      findsWidgets,
    );
    expect(cover('newest1'), findsNothing);
    expect(cover('p10'), findsNothing);
  });
}
