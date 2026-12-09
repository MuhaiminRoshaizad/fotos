import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/media/media_repository.dart';
import '../../../core/media/reading_progress.dart';
import '../../viewer/presentation/viewer_screen.dart';
import '../data/galleries.dart';
import 'albums_providers.dart';

/// Opens [chapter], an album on a shelf, in the reader: at [page] when
/// given, else where it was left, or at its first page when it is finished
/// or was never opened. A chapter with no pictures opens as an album.
Future<void> openChapter(
  BuildContext context,
  WidgetRef ref,
  Album chapter, {
  int? page,
}) async {
  // Held while it loads: an auto-dispose provider read once with no
  // listener is dropped before its future completes.
  final ProviderSubscription<AsyncValue<List<AssetEntity>>> held = ref
      .listenManual(sortedAlbumItemsProvider(chapter.id), (_, _) {});
  final List<AssetEntity> items;
  try {
    items = await ref.read(sortedAlbumItemsProvider(chapter.id).future);
  } finally {
    held.close();
  }
  final String? folder = albumKey(chapter);
  final ChapterProgress? progress = folder == null
      ? null
      : (await ref.read(readingProgressProvider.future))[folder];
  if (!context.mounted) return;
  final List<AssetEntity> pictures = <AssetEntity>[
    for (final AssetEntity e in items)
      if (e.type != AssetType.video) e,
  ];
  if (pictures.isEmpty) {
    context.push('/albums/folder/${chapter.id}');
    return;
  }
  final int at =
      (page ?? (progress == null || progress.read ? 0 : progress.page)).clamp(
        0,
        pictures.length - 1,
      );
  context.push(
    '/viewer',
    extra: ViewerArgs(
      items: items,
      index: items.indexOf(pictures[at]),
      heroPrefix: 'chapter-${chapter.id}',
      folder: folder,
      title: chapter.name,
    ),
  );
}
