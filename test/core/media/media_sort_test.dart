import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_sort.dart';
import 'package:photo_manager/photo_manager.dart';

AssetEntity _a(String id, String title, int seconds) => AssetEntity(
  id: id,
  typeInt: 2,
  width: 1,
  height: 1,
  duration: seconds,
  title: title,
);

void main() {
  final List<AssetEntity> newestFirst = <AssetEntity>[
    _a('1', 'beach.mp4', 30),
    _a('2', 'Alley.mp4', 90),
    _a('3', 'cake.mp4', 5),
  ];

  List<String> ids(MediaSort s) =>
      s.apply(newestFirst).map((AssetEntity e) => e.id).toList();

  test('date taken keeps the library order, or reverses it', () {
    expect(ids(MediaSort.standard), <String>['1', '2', '3']);
    expect(ids(const MediaSort(MediaSortBy.taken, reversed: true)), <String>[
      '3',
      '2',
      '1',
    ]);
  });

  test('name sorts A to Z ignoring case', () {
    expect(ids(const MediaSort(MediaSortBy.name)), <String>['2', '1', '3']);
  });

  test('name sorts page numbers naturally, not as text', () {
    final List<AssetEntity> pages = <AssetEntity>[
      _a('p10', '10.jpg', 1),
      _a('p2', '2.jpg', 1),
      _a('p1', '1.jpg', 1),
    ];
    final List<String> order = const MediaSort(
      MediaSortBy.name,
    ).apply(pages).map((AssetEntity e) => e.id).toList();
    expect(order, <String>['p1', 'p2', 'p10']);
  });

  test('length sorts longest first by default', () {
    expect(ids(const MediaSort(MediaSortBy.length)), <String>['2', '1', '3']);
  });

  test('encode and decode round-trip, unknown values fall back', () {
    const MediaSort s = MediaSort(MediaSortBy.name, reversed: true);
    final MediaSort back = MediaSort.decode(s.encode());
    expect(back.by, MediaSortBy.name);
    expect(back.reversed, isTrue);
    expect(MediaSort.decode('nonsense').by, MediaSortBy.taken);
  });

  test('only date order groups by date', () {
    expect(MediaSort.standard.groupsByDate, isTrue);
    expect(const MediaSort(MediaSortBy.name).groupsByDate, isFalse);
  });

  group('favourites first', () {
    AssetEntity f(String id, String title, int seconds, {bool fav = false}) =>
        AssetEntity(
          id: id,
          typeInt: 2,
          width: 1,
          height: 1,
          duration: seconds,
          title: title,
          isFavorite: fav,
        );
    final List<AssetEntity> mixed = <AssetEntity>[
      f('1', 'beach.mp4', 30),
      f('2', 'Alley.mp4', 90, fav: true),
      f('3', 'cake.mp4', 5),
      f('4', 'dog.mp4', 60, fav: true),
    ];
    List<String> order(MediaSort s) =>
        s.apply(mixed).map((AssetEntity e) => e.id).toList();

    test('puts favourites at the top, each part in the album order', () {
      const MediaSort byDate = MediaSort(
        MediaSortBy.taken,
        favouritesFirst: true,
      );
      expect(order(byDate), <String>['2', '4', '1', '3']);
      expect(
        order(
          const MediaSort(
            MediaSortBy.taken,
            reversed: true,
            favouritesFirst: true,
          ),
        ),
        <String>['4', '2', '3', '1'],
      );
      expect(
        order(const MediaSort(MediaSortBy.name, favouritesFirst: true)),
        <String>['2', '4', '1', '3'],
      );
      expect(
        order(const MediaSort(MediaSortBy.length, favouritesFirst: true)),
        <String>['2', '4', '1', '3'],
      );
    });

    test('off, favourites stay where the order puts them', () {
      expect(order(MediaSort.standard), <String>['1', '2', '3', '4']);
    });

    test('is saved, and a sort saved before it existed reads as off', () {
      const MediaSort s = MediaSort(
        MediaSortBy.length,
        reversed: true,
        favouritesFirst: true,
      );
      final MediaSort back = MediaSort.decode(s.encode());
      expect(back.by, MediaSortBy.length);
      expect(back.reversed, isTrue);
      expect(back.favouritesFirst, isTrue);
      expect(MediaSort.decode('name:1').favouritesFirst, isFalse);
      expect(const MediaSort(MediaSortBy.name).encode(), 'name:0');
    });
  });
}
