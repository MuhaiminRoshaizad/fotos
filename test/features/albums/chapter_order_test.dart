import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/media/media_sort.dart';
import 'package:fotos/features/albums/data/album_prefs.dart';
import 'package:fotos/features/albums/data/galleries.dart';
import 'package:fotos/features/albums/presentation/album_sheets.dart';
import 'package:fotos/features/albums/presentation/albums_providers.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

Album _album(String id, String rel) => Album(
  id: id,
  name: rel.split('/').last,
  count: 3,
  path: AssetPathEntity(id: id, name: rel.split('/').last),
  cover: AssetEntity(
    id: 'c$id',
    typeInt: 1,
    width: 1,
    height: 1,
    relativePath: '$rel/',
  ),
);

/// A page named [title], extracted at [second]: later pages are not always
/// written later.
AssetEntity _page(String title, int second) => AssetEntity(
  id: title,
  typeInt: 1,
  width: 1,
  height: 1,
  title: title,
  createDateSecond: second,
);

void main() {
  late ProviderContainer c;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    c = ProviderContainer(
      overrides: [
        mediaRepositoryProvider.overrideWithValue(
          FakeMediaRepository(
              items: <AssetEntity>[
                _page('010.jpg', 3),
                _page('002.jpg', 2),
                _page('001.jpg', 1),
              ],
            )
            ..albumList = <Album>[
              _album('1', 'comics/album/Haikyuu/Ch 001'),
              _album('2', 'DCIM/Camera'),
            ],
        ),
      ],
    );
    addTearDown(c.dispose);
    await c.read(galleriesProvider.future);
    await c.read(galleriesProvider.notifier).follow('comics', 'comics/album');
  });

  test('a chapter on a shelf lists its pages by name, whatever the '
      'albums sort', () async {
    await c.read(albumPrefsProvider.future);
    for (final String id in <String>['1', '2']) {
      await c
          .read(albumPrefsProvider.notifier)
          .setSort(id, const MediaSort(MediaSortBy.size));
    }
    expect((await c.read(albumSortProvider('1').future)).by, MediaSortBy.name);
    expect(
      <String?>[
        for (final AssetEntity e in await c.read(
          sortedAlbumItemsProvider('1').future,
        ))
          e.title,
      ],
      <String>['001.jpg', '002.jpg', '010.jpg'],
    );
    // An album off the shelf keeps the sort chosen for it.
    expect((await c.read(albumSortProvider('2').future)).by, MediaSortBy.size);
  });

  test('a chapter on a shelf has no Sort in its menu; other albums do', () {
    final Album chapter = _album('1', 'comics/album/Haikyuu/Ch 001');
    expect(
      albumOptionsFor(chapter, chapter: true, shelved: true),
      isNot(contains(AlbumOption.sort)),
    );
    expect(albumOptionsFor(chapter), contains(AlbumOption.sort));
  });
}
