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
import 'package:fotos/features/albums/presentation/series_chapters.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';
import 'package:fotos/core/selection/selection.dart';

import '../../support/hold_and_drag.dart';

const String _series = 'comics/album/Haikyuu';

Album _chapter(String id, String name) => Album(
  id: id,
  name: name,
  count: 3,
  path: AssetPathEntity(id: id, name: name),
  cover: AssetEntity(
    id: 'c$id',
    typeInt: 1,
    width: 1,
    height: 1,
    relativePath: '$_series/$name/',
  ),
);

final List<Album> _chapters = <Album>[
  _chapter('1', 'Ch 001'),
  _chapter('2', 'Ch 002'),
  _chapter('3', 'Ch 003'),
];

ChapterProgress _read() => ChapterProgress(
  page: 2,
  total: 3,
  read: true,
  at: DateTime.fromMillisecondsSinceEpoch(1),
);

class _NoEmpty extends EmptyAlbumsNotifier {
  @override
  Future<List<String>> build() async => const <String>[];
}

class _Shelf extends GalleriesNotifier {
  @override
  Future<List<Gallery>> build() async => <Gallery>[
    Gallery(
      id: '${galleryIdPrefix}1',
      name: 'comics',
      albumIds: const <String>['1', '2', '3'],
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

  test('unread chapters keep reading order and read ones come latest '
      'first', () {
    final ({List<Album> unread, List<Album> read}) split = splitChapters(
      <String, ChapterProgress>{
        '$_series/Ch 001': _read(),
        '$_series/Ch 003': _read(),
        'comics/album/Berserk/Ch 002': _read(),
      },
      _series,
      <Album>[..._chapters, _chapter('4', 'Ch 004')],
    );
    expect(
      <String>[for (final Album a in split.unread) a.name],
      <String>['Ch 002', 'Ch 004'],
    );
    expect(
      <String>[for (final Album a in split.read) a.name],
      <String>['Ch 003', 'Ch 001'],
    );
  });

  /// Opens Haikyuu's page on the comics shelf at Pixel 9 Pro size with a
  /// 48 dp navigation bar.
  Future<ProviderContainer> openSeries(WidgetTester tester) async {
    const double dpr = 2.625;
    tester.view.physicalSize = const Size(412 * dpr, 915 * dpr);
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = const FakeViewPadding(bottom: 48 * dpr);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48 * dpr);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          mediaRepositoryProvider.overrideWithValue(
            FakeMediaRepository(
              items: <AssetEntity>[
                for (int i = 1; i <= 3; i++)
                  AssetEntity(
                    id: 'p$i',
                    typeInt: 1,
                    width: 1,
                    height: 1,
                    title: '00$i.jpg',
                  ),
              ],
            ),
          ),
          // Android names a chapter's folder; here it is its name in the
          // series.
          albumFolderProvider.overrideWith(
            (Ref ref, String id) async =>
                '$_series/${_chapters.firstWhere((Album a) => a.id == id).name}',
          ),
          albumsProvider.overrideWith((Ref ref) async => _chapters),
          emptyAlbumsProvider.overrideWith(_NoEmpty.new),
          galleriesProvider.overrideWith(_Shelf.new),
        ],
        child: const FotosApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Albums').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GalleryTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haikyuu'));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(FotosApp)));
  }

  List<String> tiles(WidgetTester tester) => <String>[
    for (final AlbumTile t in tester.widgetList<AlbumTile>(
      find.byType(AlbumTile),
    ))
      t.album.name,
  ];

  /// The number [label]'s count shows, on screen or under the reader.
  String count(WidgetTester tester, String label) {
    final Finder live = find.byWidgetPredicate(
      (Widget w) => w is LiveCount && w.label == label,
      skipOffstage: false,
    );
    return tester
        .widgetList<Text>(
          find.descendant(
            of: live,
            matching: find.byType(Text),
            skipOffstage: false,
          ),
        )
        .map((Text t) => t.data)
        .where((String? s) => s != label)
        .last!;
  }

  testWidgets('a series opens on its unread chapters, with the read ones a '
      'tap away, latest first', (WidgetTester tester) async {
    final ProviderContainer c = await openSeries(tester);
    expect(tiles(tester), <String>['Ch 001', 'Ch 002', 'Ch 003']);
    expect(count(tester, 'Unread'), '3');
    expect(count(tester, 'Read'), '0');

    await c.read(readingProgressProvider.notifier).markRead(<String>[
      '$_series/Ch 001',
      '$_series/Ch 002',
    ]);
    await tester.pumpAndSettle();
    expect(tiles(tester), <String>['Ch 003']);
    expect(count(tester, 'Unread'), '1');
    expect(count(tester, 'Read'), '2');

    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(tiles(tester), <String>['Ch 002', 'Ch 001']);
    expect(
      find.text('Latest first. Hold a chapter to mark it unread.'),
      findsOneWidget,
    );
    expect(find.text('Continue reading'), findsNothing);

    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    expect(tiles(tester), <String>['Ch 003']);
  });

  testWidgets('holding a chapter while selecting and dragging selects every '
      'chapter passed', (WidgetTester tester) async {
    final ProviderContainer c = await openSeries(tester);
    await tester.longPress(find.text('Ch 001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select').last);
    await tester.pumpAndSettle();

    await holdAndDrag(tester, find.text('Ch 002'), find.text('Ch 003'));
    expect(c.read(selectionProvider).ids, <String>{'1', '2', '3'});
  });

  testWidgets('Back while selecting chapters ends selecting and stays on '
      'the page', (WidgetTester tester) async {
    final ProviderContainer c = await openSeries(tester);
    await tester.longPress(find.text('Ch 001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select').last);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.read(selectionProvider).active, isFalse);
    expect(tiles(tester), <String>['Ch 001', 'Ch 002', 'Ch 003']);
  });

  testWidgets('a chapter finished in the reader moves to Read, and the '
      'counts roll once the page shows again', (WidgetTester tester) async {
    final ProviderContainer c = await openSeries(tester);
    await tester.tap(find.text('Ch 001'));
    await tester.pumpAndSettle();
    await c
        .read(readingProgressProvider.notifier)
        .seen('$_series/Ch 001', 2, 3);
    await tester.pumpAndSettle();
    // Under the reader the counts wait.
    expect(count(tester, 'Unread'), '3');

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still closing: the count has not moved yet.
    expect(count(tester, 'Unread'), '3');
    // Once the reader has gone, it rolls: old and new numbers both there.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(count(tester, 'Unread'), '2');
    expect(count(tester, 'Read'), '1');
    expect(tiles(tester), <String>['Ch 002', 'Ch 003']);
  });

  testWidgets('Mark this and earlier as read catches a series up, and Undo '
      'puts it back', (WidgetTester tester) async {
    final ProviderContainer c = await openSeries(tester);
    await tester.longPress(find.text('Ch 001'));
    await tester.pumpAndSettle();
    expect(find.text('Mark this and earlier as read'), findsNothing);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Ch 003'));
    await tester.pumpAndSettle();
    const double barTop = 915 - 48;
    expect(
      tester.getBottomLeft(find.text('Delete album')).dy,
      lessThan(barTop),
    );
    await tester.tap(find.text('Mark this and earlier as read'));
    await tester.pumpAndSettle();
    expect(
      find.text('Marked 3 chapters as read, up to Ch 003'),
      findsOneWidget,
    );
    expect(find.text('You\'re up to date'), findsOneWidget);
    expect(count(tester, 'Read'), '3');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(c.read(readingProgressProvider).value, isEmpty);
    expect(tiles(tester), <String>['Ch 001', 'Ch 002', 'Ch 003']);
    expect(count(tester, 'Unread'), '3');
  });
}
