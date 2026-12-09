import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/media/media_providers.dart';
import '../../../core/media/chapters.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/reading_progress.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/large_title_scaffold.dart';
import '../data/galleries.dart';
import 'albums_providers.dart';
import 'continue_reading.dart';
import 'album_selection.dart';
import 'album_tiles.dart';
import 'gallery_sheets.dart';
import '../../viewer/presentation/viewer_screen.dart';
import '../../../core/widgets/bottom_bar_space.dart';

/// A gallery's albums, in the gallery's own order. A gallery following a
/// folder of series folders is a shelf: one tile per series, and with
/// [series] set, the page of that series' chapters.
class GalleryScreen extends ConsumerWidget {
  const GalleryScreen({super.key, required this.galleryId, this.series});

  final String galleryId;

  /// A series on the gallery's shelf, by its folder's name.
  final String? series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Gallery? gallery;
    for (final Gallery g
        in ref.watch(galleriesProvider).value ?? const <Gallery>[]) {
      if (g.id == galleryId) gallery = g;
    }
    final Gallery? g = gallery;
    final AsyncValue<List<Album>> albums = ref.watch(albumsProvider);
    final double bottom = bottomClearance(context);
    final String? folder = g?.folder;
    final String? series = folder == null ? null : this.series;
    final String? shown = series == null ? folder : '$folder/$series';
    return LargeTitleScaffold(
      title: series ?? g?.name ?? '',
      leading: BackBarButton(
        label: series == null ? 'Albums' : g?.name ?? 'Albums',
      ),
      subtitle: shown == null
          ? null
          : 'Follows ${shown.split('/').join(' › ')}',
      trailing: g == null || series != null
          ? const <Widget>[]
          : <Widget>[
              BarButton.icon(
                icon: CupertinoIcons.plus,
                tooltip: 'Add albums',
                onPressed: () => addAlbumsTo(context, ref, g),
              ),
              BarButton.icon(
                icon: CupertinoIcons.ellipsis,
                tooltip: 'Gallery options',
                onPressed: () async {
                  if (await showGalleryOptions(context, ref, g) &&
                      context.mounted) {
                    context.pop();
                  }
                },
              ),
            ],
      body: (BuildContext context, Widget header) {
        Widget headed(Widget state) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            header,
            Expanded(child: state),
          ],
        );
        if (g == null) {
          return headed(
            ref.watch(galleriesProvider).isLoading
                ? const AlbumGridSkeleton(top: AppSpacing.sm)
                : const EmptyState(
                    icon: CupertinoIcons.rectangle_stack,
                    title: 'This gallery is gone',
                    message:
                        'It was ungrouped. Its albums are on the Albums '
                        'tab.',
                  ),
          );
        }
        return albums.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => headed(const AlbumGridSkeleton(top: AppSpacing.sm)),
          error: (_, _) => headed(
            EmptyState(
              icon: CupertinoIcons.exclamationmark_circle,
              title: 'Couldn\'t load this gallery',
              message: 'Something went wrong reading the photo library.',
              actionLabel: 'Try again',
              onAction: () => ref.invalidate(albumsProvider),
            ),
          ),
          data: (List<Album> all) {
            final List<Album> inside = g.order.apply(<Album>[
              for (final Album a in all)
                if (g.albumIds.contains(a.id)) a,
            ]);
            if (inside.isEmpty) {
              return headed(
                EmptyState(
                  icon: CupertinoIcons.rectangle_stack_badge_plus,
                  title: 'No albums in ${g.name} yet',
                  message:
                      'Add albums to keep them together here. Their '
                      'photos stay where they are.',
                  actionLabel: 'Add albums',
                  onAction: () => addAlbumsTo(context, ref, g),
                ),
              );
            }
            final int columns = albumColumns(context);
            final Shelf? shelf = folder == null ? null : shelve(folder, inside);
            final List<Album> albums = series != null
                ? shelf!.series[series] ?? const <Album>[]
                : (shelf?.series.isNotEmpty ?? false)
                ? shelf!.albums
                : inside;
            final Map<String, List<Album>> shelved = series == null
                ? shelf?.series ?? const <String, List<Album>>{}
                : const <String, List<Album>>{};
            if (series != null && albums.isEmpty) {
              return headed(
                EmptyState(
                  icon: CupertinoIcons.rectangle_stack,
                  title: 'No chapters in $series',
                  message:
                      'Its folder is empty or gone. Chapters extracted '
                      'into it show up here.',
                ),
              );
            }
            final List<Widget> tiles = <Widget>[
              for (final MapEntry<String, List<Album>> e in shelved.entries)
                SeriesTile(
                  key: ValueKey<String>('series:${e.key}'),
                  name: e.key,
                  series: '$folder/${e.key}',
                  chapters: e.value,
                  location: galleryLocation(g.id, series: e.key),
                ),
              for (final Album a in albums)
                AlbumTile(
                  key: ValueKey<String>(a.id),
                  album: a,
                  onSelect: () => startAlbumSelection(ref, first: a.id),
                ),
            ];
            return EntranceScope(
              child: CustomScrollView(
                slivers: <Widget>[
                  SliverToBoxAdapter(child: header),
                  if (shown != null)
                    SliverToBoxAdapter(
                      child: shelved.isEmpty
                          ? _Continue(series: shown, chapters: albums)
                          : _ShelfContinue(shelf: folder!, series: shelved),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.sm),
                  ),
                  AlbumGrid(
                    tiles: <Widget>[
                      for (final (int i, Widget t) in tiles.indexed)
                        SlideUpIn(index: i ~/ columns, child: t),
                    ],
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: bottom)),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Continue reading on a shelf: the series whose chapter was read last.
class _ShelfContinue extends ConsumerWidget {
  const _ShelfContinue({required this.shelf, required this.series});

  /// The followed folder, as a readingKey.
  final String shelf;

  /// The shelf's series by name.
  final Map<String, List<Album>> series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? last = lastSeriesIn(
      ref.watch(readingProgressProvider).value ??
          const <String, ChapterProgress>{},
      shelf,
    );
    final List<Album>? chapters = last == null
        ? null
        : series[last.substring(shelf.length + 1)];
    return _Continue(
      series: last ?? shelf,
      chapters: chapters ?? const <Album>[],
    );
  }
}

/// Continue reading for a gallery that follows [series], whose albums are
/// its [chapters]; nothing before a chapter is read or after the last.
class _Continue extends ConsumerWidget {
  const _Continue({required this.series, required this.chapters});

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
        .watch(albumItemsProvider(chapter.id))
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
            context.push(
              '/viewer',
              extra: ViewerArgs(
                items: items,
                index: items.indexOf(pictures[page]),
                heroPrefix: 'continue-${chapter.id}',
                folder: to.folder,
                title: chapter.name,
              ),
            );
          },
        ),
      ),
    );
  }
}
