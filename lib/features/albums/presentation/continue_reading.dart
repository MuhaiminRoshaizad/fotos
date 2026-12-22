import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../../../core/media/chapters.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/reading_progress.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/inset_group.dart';
import '../../../core/widgets/motion.dart';
import 'albums_providers.dart';
import 'open_chapter.dart';

/// Continue reading, at the top of a series: the page to pick up from,
/// which chapter and page it is, and how far into that chapter.
class ContinueCard extends StatelessWidget {
  const ContinueCard({
    super.key,
    required this.chapter,
    required this.page,
    required this.total,
    required this.cover,
    required this.onTap,
  });

  final String chapter;

  /// From 0.
  final int page;
  final int total;

  /// The page itself; null while it loads.
  final AssetEntity? cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String where = '$chapter · page ${page + 1} of $total';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Pressable(
        onTap: onTap,
        label: 'Continue reading, $where',
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: cs.groupedRow,
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.sm),
                child: SizedBox(
                  width: 56,
                  height: 56 * 4 / 3,
                  child: ColoredBox(
                    color: cs.surfaceContainerHigh,
                    child: cover == null
                        ? null
                        : Image(
                            image: AssetEntityImageProvider(
                              cover!,
                              isOriginal: false,
                              thumbnailSize: const ThumbnailSize(168, 224),
                            ),
                            fit: BoxFit.cover,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Continue reading',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      where,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: LinearProgressIndicator(
                        value: total <= 0 ? 0 : (page + 1) / total,
                        minHeight: 4,
                        color: cs.primary,
                        backgroundColor: cs.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Continue reading for a gallery that follows [series], whose albums are
/// its [chapters]; nothing before a chapter is read or after the last.
class SeriesContinue extends ConsumerWidget {
  const SeriesContinue({
    super.key,
    required this.series,
    required this.chapters,
  });

  final String series;
  final List<Album> chapters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ({String folder, int page})? to = continueAt(
      ref.watch(readingProgressProvider).value ??
          const <String, ChapterProgress>{},
      series,
      <String>[for (final Album a in chapters) a.name],
    );
    final String? name = to?.folder.substring(series.length + 1);
    Album? album;
    for (final Album a in chapters) {
      if (a.name == name) album = a;
    }
    final Album? chapter = album;
    final Duration time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.medium;
    if (to == null || chapter == null) {
      return AnimatedSize(duration: time, child: const SizedBox(width: 0));
    }
    final List<AssetEntity>? items = ref
        .watch(sortedAlbumItemsProvider(chapter.id))
        .value;
    final List<AssetEntity> pictures = <AssetEntity>[
      for (final AssetEntity e in items ?? const <AssetEntity>[])
        if (e.type != AssetType.video) e,
    ];
    final int total = pictures.isEmpty
        ? (ref.watch(readingProgressProvider).value?[to.folder]?.total ?? 0)
        : pictures.length;
    final int page = total == 0 ? 0 : to.page.clamp(0, total - 1);
    return AnimatedSize(
      duration: time,
      curve: AppMotion.decelerate,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: ContinueCard(
          chapter: chapter.name,
          page: page,
          total: total,
          cover: page < pictures.length ? pictures[page] : null,
          onTap: () {
            if (items == null || page >= pictures.length) return;
            openChapter(context, ref, chapter, page: page);
          },
        ),
      ),
    );
  }
}
