import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/media_sort.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/platform/native_channel.dart';
import '../data/album_prefs.dart';
import '../data/galleries.dart';

/// The album with [id], looked up fresh so renames and moves show at once.
final albumProvider = FutureProvider.autoDispose.family<Album?, String>((
  Ref ref,
  String id,
) async {
  final List<Album> all = await ref.watch(albumsProvider.future);
  for (final Album a in all) {
    if (a.id == id) return a;
  }
  return null;
});

/// The album's folder as a reading key, for its reading mode.
final albumFolderProvider = FutureProvider.autoDispose.family<String?, String>((
  Ref ref,
  String id,
) async {
  final Album? album = await ref.watch(albumProvider(id).future);
  final String? path = await album?.path.relativePathAsync;
  return path == null ? null : readingKey(path);
});

final albumItemsProvider = FutureProvider.autoDispose
    .family<List<AssetEntity>, String>((Ref ref, String id) async {
      final Album? album = await ref.watch(albumProvider(id).future);
      if (album == null) return <AssetEntity>[];
      return ref.read(mediaRepositoryProvider).albumItems(album);
    });

/// Whether [album] is a chapter on a shelf, inside a folder a gallery
/// follows.
bool onShelf(List<String> shelves, Album album) =>
    shelfOf(shelves, albumKey(album)) != null;

/// The order album [id] shows in: by name for a chapter on a shelf, whose
/// pages are numbered files, else the sort chosen for it.
final albumSortProvider = FutureProvider.autoDispose.family<MediaSort, String>((
  Ref ref,
  String id,
) async {
  final AlbumPrefs prefs = await ref.watch(albumPrefsProvider.future);
  await ref.watch(galleriesProvider.future);
  final Album? album = await ref.watch(albumProvider(id).future);
  return album != null && onShelf(ref.watch(shelvesProvider), album)
      ? const MediaSort(MediaSortBy.name)
      : prefs.sortFor(id);
});

/// The album's items in its sort order. Sorted here rather than in the
/// screen: mapping the screen's value drops the old list while a new one
/// loads, and the grid then gives way to the skeleton and loses its place.
final sortedAlbumItemsProvider = FutureProvider.autoDispose
    .family<List<AssetEntity>, String>((Ref ref, String id) async {
      final MediaSort sort = await ref.watch(albumSortProvider(id).future);
      final List<AssetEntity> items = await ref.watch(
        albumItemsProvider(id).future,
      );
      return sort.apply(
        items,
        sizes: sort.by == MediaSortBy.size
            ? await ref.watch(mediaSizesProvider.future)
            : const <String, int>{},
      );
    });

/// A chapter's cover: its first picture in page order, the page the reader
/// opens on. Its newest file is no use: pages from a ZIP carry no date
/// taken, so the newest is whichever Android added last, the final page.
final chapterCoverProvider = FutureProvider.autoDispose
    .family<AssetEntity?, String>((Ref ref, String id) async {
      final List<AssetEntity> pages = await ref.watch(
        sortedAlbumItemsProvider(id).future,
      );
      for (final AssetEntity e in pages) {
        if (e.type != AssetType.video) return e;
      }
      return null;
    });

/// Android's trash, soonest to expire first.
final trashProvider = FutureProvider.autoDispose<List<TrashedItem>>((
  Ref ref,
) async {
  ref.watch(mediaChangesProvider);
  return ref.read(nativeChannelProvider).trash();
});

/// A trashed item's thumbnail, cached while the trash screen is open.
final trashThumbnailProvider = FutureProvider.autoDispose
    .family<Uint8List?, TrashedItem>(
      (Ref ref, TrashedItem item) =>
          ref.read(nativeChannelProvider).trashThumbnail(item, 256),
    );

/// An asset by id, for album covers the user picked.
final assetByIdProvider = FutureProvider.autoDispose
    .family<AssetEntity?, String>(
      (Ref ref, String id) => AssetEntity.fromId(id),
    );
