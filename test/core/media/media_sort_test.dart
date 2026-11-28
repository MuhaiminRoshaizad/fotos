import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_sort.dart';
import 'package:fotos/core/widgets/scroll_handle.dart';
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

  test('size sorts largest first, and smallest first reversed', () {
    const Map<String, int> sizes = <String, int>{
      '1': 2500000,
      '2': 900000,
      '3': 1400000000,
    };
    List<String> bySize(MediaSort s) => s
        .apply(newestFirst, sizes: sizes)
        .map((AssetEntity e) => e.id)
        .toList();
    expect(bySize(const MediaSort(MediaSortBy.size)), <String>['3', '1', '2']);
    expect(bySize(const MediaSort(MediaSortBy.size, reversed: true)), <String>[
      '2',
      '1',
      '3',
    ]);
    expect(const MediaSort(MediaSortBy.size).groupsByDate, isFalse);
  });

  test('an item with no known size sorts as the smallest', () {
    final List<String> order = const MediaSort(MediaSortBy.size)
        .apply(newestFirst, sizes: const <String, int>{'2': 10, '3': 20})
        .map((AssetEntity e) => e.id)
        .toList();
    expect(order, <String>['3', '2', '1']);
  });

  test('a list sorted by size says each item size on the handle, in '
      'bands from Under 1 MB to Over 1 GB', () {
    final HandleLabel Function(AssetEntity, int, int) label = sortHandleLabel(
      MediaSortBy.size,
      sizes: const <String, int>{'1': 2500000, '3': 1400000000},
    )!;
    expect(
      label(newestFirst[0], 0, 3),
      const HandleLabel('2.5 MB', mark: '1 to 10 MB'),
    );
    expect(
      label(newestFirst[2], 2, 3),
      const HandleLabel('1.4 GB', mark: 'Over 1 GB'),
    );
    expect(sizeBand(150000000), '100 MB to 1 GB');
    expect(sizeBand(45000000), '10 to 100 MB');
    expect(sizeBand(380000), 'Under 1 MB');
  });

  test('the Sort sheet lists date taken, size, length and name', () {
    expect(
      <String>[for (final MediaSortBy b in MediaSortBy.values) b.label],
      <String>['Date taken', 'Size', 'Length', 'Name'],
    );
    expect(MediaSortBy.size.directions, ('Largest first', 'Smallest first'));
  });

  test('a saved size sort reads back, and older saved sorts still read', () {
    const MediaSort s = MediaSort(MediaSortBy.size, reversed: true);
    expect(s.encode(), 'size:1');
    expect(MediaSort.decode('size:1').by, MediaSortBy.size);
    expect(MediaSort.decode('length:0').by, MediaSortBy.length);
    expect(MediaSort.decode('name:1').by, MediaSortBy.name);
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
