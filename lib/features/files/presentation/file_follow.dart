import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

import '../../../core/format/natural_sort.dart';
import '../../../core/media/album_id.dart';
import '../../../core/media/hidden_folders.dart';
import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/media/reading_progress.dart';
import '../../albums/data/album_prefs.dart';
import '../../albums/data/galleries.dart';
import '../../albums/presentation/follow_albums.dart';
import '../domain/file_entry.dart';
import 'files_providers.dart';

/// Pins and a folder's own sort stay with what was renamed or moved
/// ([moves], old path to new), and so do the albums of each folder and
/// every folder inside it. Each store is written once for the lot.
///
/// It takes [providers] rather than a ref: the row that started it can be
/// gone by the time it runs.
Future<void> followRenamed(
  ProviderContainer providers,
  Map<String, String> moves,
) async {
  if (moves.isEmpty) return;
  await providers.read(topPinsProvider.notifier).follow(moves);
  await providers.read(filesTabPinsProvider.notifier).follow(moves);
  await providers.read(fileSortsProvider.notifier).follow(moves);
  await providers.read(hiddenFoldersProvider.notifier).follow(moves);
  await providers.read(extractTargetsProvider.notifier).follow(moves);
  final Map<String, String> albums = <String, String>{};
  for (final MapEntry<String, String> m in moves.entries) {
    albums.addAll(await _albumsMoved(m.key, m.value));
  }
  await followAlbums(providers, albums);
  final String? root = providers.read(storageRootProvider).value;
  if (root == null) return;
  String key(String path) =>
      readingKey(p.split(p.relative(path, from: root)).join('/'));
  final Map<String, String> keys = <String, String>{
    for (final MapEntry<String, String> m in moves.entries)
      key(m.key): key(m.value),
  };
  await providers.read(readModesProvider.notifier).follow(keys);
  await providers.read(readingProgressProvider.notifier).follow(keys);
  await providers.read(galleriesProvider.notifier).followFolder(keys);
}

/// Old album id to new for a folder now at [to], once at [from], and every
/// folder inside it; nothing for a file.
Future<Map<String, String>> _albumsMoved(String from, String to) async {
  if (!await FileSystemEntity.isDirectory(to)) return <String, String>{};
  final Map<String, String> moved = <String, String>{
    albumIdOf(from): albumIdOf(to),
  };
  try {
    await for (final FileSystemEntity e in Directory(
      to,
    ).list(recursive: true, followLinks: false)) {
      if (e is Directory) {
        moved[albumIdOf(from + e.path.substring(to.length))] = albumIdOf(
          e.path,
        );
      }
    }
  } on FileSystemException {
    // A folder that can't be read keeps what was gathered before it.
  }
  return moved;
}

/// Sets the cover of the album Android forms from each freshly extracted
/// comic in [targets] to its first page (the first image by natural name,
/// the page the ZIP showed), unless the user has already chosen one.
/// Best-effort: a comic Android has not indexed keeps its default cover.
/// The pages were scanned as they were written, so the albums are read
/// once for the lot.
Future<void> coverExtractedComics(
  ProviderContainer providers,
  List<String> targets,
) async {
  if (targets.isEmpty) return;
  try {
    final String root = await providers.read(storageRootProvider.future);
    providers.invalidate(albumsProvider);
    final List<Album> albums = await providers.read(albumsProvider.future);
    for (final String target in targets) {
      await _cover(providers, root, albums, target);
    }
  } on Exception {
    // A cover is a nicety: a library that can't be read leaves the default
    // covers, and never breaks an extraction that worked.
  }
}

Future<void> _cover(
  ProviderContainer providers,
  String root,
  List<Album> albums,
  String target,
) async {
  try {
    // A comic's pages may be flat or sit inside one folder.
    final List<String> images = <String>[
      await for (final FileSystemEntity e in Directory(
        target,
      ).list(recursive: true, followLinks: false))
        if (e is File) e.path,
    ];
    final String? pageOne = firstImagePath(images);
    if (pageOne == null) return;
    final String folder = p.dirname(pageOne); // the album's folder on disk
    final String name = p.basename(folder);
    final String rel = _trimSlashes(p.relative(folder, from: root));
    Album? album;
    for (final Album a in albums) {
      if (a.name != name) continue;
      final String? r = await a.path.relativePathAsync;
      if (r != null && _trimSlashes(r) == rel) {
        album = a;
        break;
      }
    }
    if (album == null) return;
    // Only fill an empty cover; never override one the user chose.
    final AlbumPrefs prefs = await providers.read(albumPrefsProvider.future);
    if (prefs.covers.containsKey(album.id)) return;
    final List<AssetEntity> items = await providers
        .read(mediaRepositoryProvider)
        .albumItems(album);
    if (items.isEmpty) return;
    final String want = p.basename(pageOne);
    final AssetEntity first = items.firstWhere(
      (AssetEntity a) => (a.title ?? '') == want,
      orElse: () =>
          (List<AssetEntity>.of(items)..sort(
                (AssetEntity a, AssetEntity b) =>
                    naturalCompare(a.title ?? '', b.title ?? ''),
              ))
              .first,
    );
    await providers
        .read(albumPrefsProvider.notifier)
        .setCover(album.id, first.id);
  } on Exception {
    // This comic keeps its default cover; the others still get theirs.
  }
}

/// A relative path without leading or trailing slashes, so a filesystem path
/// and photo_manager's (which carries a trailing slash) compare equal.
String _trimSlashes(String s) => s.replaceAll(RegExp(r'^/+|/+$'), '');
