import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/format/formatters.dart';
import '../../../core/haptics/app_haptics.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/media/reading_progress.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/selection/selection.dart';
import '../../../core/selection/sweep_select.dart';
import '../../../core/widgets/lift_menu.dart';
import '../../../core/widgets/reading_marks.dart';
import '../../../core/widgets/select_check.dart';
import '../data/album_prefs.dart';
import '../data/galleries.dart';
import 'album_sheets.dart';
import 'albums_providers.dart';
import 'gallery_sheets.dart';
import 'open_chapter.dart';

/// Columns of album tiles at this screen width: two on phones, more on
/// tablets so covers stay a sensible size.
int albumColumns(BuildContext context) {
  final double width = MediaQuery.sizeOf(context).width;
  return width >= 900 ? 5 : (width >= 600 ? 4 : 2);
}

/// Height of one album tile: the square cover plus two lines of text at the
/// user's text size. A fixed aspect ratio overflowed at large text sizes.
double albumTileExtent(BuildContext context, int columns) {
  final double width = MediaQuery.sizeOf(context).width;
  final double cover =
      (width - AppSpacing.lg * 2 - AppSpacing.md * (columns - 1)) / columns;
  final TextScaler s = MediaQuery.textScalerOf(context);
  // Name (14 on a 20 line) and count (13 on a 19 line).
  final double text = s.scale(14) / 14 * 20 + s.scale(13) / 13 * 19;
  return cover + AppSpacing.sm + text + AppSpacing.xs;
}

/// Album and gallery tiles in columns.
class AlbumGrid extends StatelessWidget {
  const AlbumGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final int columns = albumColumns(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: AppSpacing.md,
          mainAxisSpacing: AppSpacing.lg,
          mainAxisExtent: albumTileExtent(context, columns),
        ),
        itemCount: tiles.length,
        itemBuilder: (BuildContext context, int i) => tiles[i],
      ),
    );
  }
}

/// The album's cover: the one picked for it, else its newest item, or for a
/// chapter on a shelf its first page. A picked cover that has since been
/// deleted falls back to the same.
AssetEntity? albumCover(WidgetRef ref, Album album, AlbumPrefs prefs) {
  final String? id = prefs.covers[album.id];
  final AssetEntity? picked = id == null
      ? null
      : ref.watch(assetByIdProvider(id)).value;
  if (picked != null) return picked;
  if (!onShelf(ref.watch(shelvesProvider), album)) return album.cover;
  // Empty while page 1 loads, so the final page never flashes up before
  // the cover fades in.
  return ref.watch(chapterCoverProvider(album.id)).value;
}

// Covers decode from the file. Android's stored thumbnails
// (MediaThumbProvider) are 480x270 for a video and look soft stretched
// over a cover this size, and there are few covers to load anyway.
Widget _coverImage(AssetEntity cover) => Image(
  key: ValueKey<String>(cover.id),
  image: AssetEntityImageProvider(
    cover,
    isOriginal: false,
    thumbnailSize: const ThumbnailSize.square(384),
  ),
  fit: BoxFit.cover,
);

/// The pin in the corner of a pinned tile.
class _PinBadge extends StatelessWidget {
  const _PinBadge();

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Positioned(
      right: AppSpacing.sm,
      top: AppSpacing.sm,
      child: CircleAvatar(
        radius: 12,
        backgroundColor: cs.surfaceContainerLowest,
        child: Icon(CupertinoIcons.pin_fill, size: 14, color: cs.primary),
      ),
    );
  }
}

/// The hold menu's Select, which starts selecting with that tile.
const Object _select = 'select';
const Object _showPages = 'pages';
const Object _readEarlier = 'readEarlier';

/// Whose selection the Albums tab's tiles join.
const String albumsSelectionOwner = 'albums';

/// A square picture with a name and a count under it, as every album and
/// gallery tile is laid out. While the Albums tab is selecting, [selected]
/// is set: the picture shrinks a little and a check shows when selected.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.picture,
    required this.name,
    required this.count,
    required this.onTap,
    this.onLongPress,
    this.id,
    this.selected,
  });

  final String label;
  final Widget picture;
  final String name;
  final String count;
  final VoidCallback onTap;

  /// Opens the tile's menu; null for a tile without one.
  final VoidCallback? onLongPress;

  /// The album or gallery, for a drag across tiles; none for a tile that
  /// can't be selected.
  final String? id;

  /// Null when not selecting.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool on = selected ?? false;
    final Widget tile = Semantics(
      button: true,
      selected: selected,
      label: label,
      hint: selected == null && onLongPress != null
          ? 'Long-press for options'
          : null,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: onTap,
        // While selecting, a hold starts a drag across tiles instead.
        onLongPress: selected == null ? onLongPress : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  AnimatedScale(
                    scale: on ? 0.9 : 1,
                    duration: AppMotion.short,
                    curve: AppMotion.emphasized,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      child: ColoredBox(
                        color: cs.surfaceContainerHigh,
                        child: picture,
                      ),
                    ),
                  ),
                  if (selected != null)
                    Positioned(
                      left: AppSpacing.sm,
                      top: AppSpacing.sm,
                      child: SelectCheck(selected: on),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ),
      ),
    );
    return id == null ? tile : SweepTarget(id: id!, child: tile);
  }
}

/// The square under [context]'s tile, where a lift menu starts from.
Rect _square(BuildContext context) {
  final RenderBox box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & Size.square(box.size.width);
}

class AlbumTile extends ConsumerWidget {
  const AlbumTile({
    super.key,
    required this.album,
    required this.onSelect,
    this.earlier = const <String>[],
  });

  final Album album;

  /// On a series page, the unread chapters before this one (readingKeys),
  /// which Mark this and earlier as read marks along with it.
  final List<String> earlier;

  /// Starts selecting with this album ticked. The page passes it, since the
  /// selection bar outlives a tile that scrolls away or rebuilds.
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AlbumPrefs prefs =
        ref.watch(albumPrefsProvider).value ?? const AlbumPrefs();
    final bool pinned = prefs.pinned.contains(album.id);
    final bool inGallery =
        galleryOf(
          ref.watch(galleriesProvider).value ?? const <Gallery>[],
          album.id,
        ) !=
        null;
    final AssetEntity? cover = albumCover(ref, album, prefs);
    // Finding the album's folder is a call to Android, so skip it until
    // something has been read or read as a comic.
    final Map<String, ChapterProgress> reading =
        ref.watch(readingProgressProvider).value ??
        const <String, ChapterProgress>{};
    final Map<String, ReadMode>? modes = ref.watch(readModesProvider).value;
    final List<String> shelves = ref.watch(shelvesProvider);
    final String? folder =
        reading.isEmpty && (modes?.isEmpty ?? true) && shelves.isEmpty
        ? null
        : ref.watch(albumFolderProvider(album.id)).value;
    final ChapterProgress? progress = folder == null ? null : reading[folder];
    final bool read = progress?.read ?? false;
    // A chapter on a shelf opens in the reader; its pages are in the menu.
    final bool shelved = onShelf(shelves, album);
    // The cover lifts out of its square with the album's menu under it.
    Future<void> hold() async {
      final Object? choice = await showLiftMenu<Object>(
        context,
        from: _square(context),
        fromRadius: AppRadii.md,
        aspectRatio: 1,
        preview: ColoredBox(
          color: cs.surfaceContainerHigh,
          child: cover == null
              ? Icon(CupertinoIcons.rectangle_stack, color: cs.onSurfaceVariant)
              : _coverImage(cover),
        ),
        actions: <LiftAction<Object>>[
          if (shelved)
            const LiftAction<Object>(
              _showPages,
              'Show pages',
              CupertinoIcons.square_grid_2x2,
            ),
          const LiftAction<Object>(
            _select,
            'Select',
            CupertinoIcons.checkmark_circle,
          ),
          for (final AlbumOption o in albumOptionsFor(
            album,
            chapter: readAsComic(modes, folder, shelves: shelves),
            shelved: shelved,
          )) ...<LiftAction<Object>>[
            LiftAction<Object>(
              o,
              o.labelFor(pinned: pinned, inGallery: inGallery, read: read),
              o.iconFor(pinned: pinned, inGallery: inGallery, read: read),
              destructive: o == AlbumOption.delete,
            ),
            if (o == AlbumOption.read && !read && earlier.isNotEmpty)
              const LiftAction<Object>(
                _readEarlier,
                'Mark this and earlier as read',
                CupertinoIcons.checkmark_alt_circle,
              ),
          ],
        ],
      );
      if (choice == null || !context.mounted) return;
      if (choice == _select) return onSelect();
      if (choice == _showPages) {
        context.push('/albums/folder/${album.id}');
        return;
      }
      if (choice == _readEarlier) {
        await markReadUpTo(context, ref, folder!, album.name, earlier);
        return;
      }
      await runAlbumOption(context, ref, album, choice as AlbumOption);
    }

    final SelectionState sel = ref.watch(selectionProvider);
    final bool selecting = sel.isActiveFor(albumsSelectionOwner);
    return _Tile(
      id: album.id,
      selected: selecting ? sel.ids.contains(album.id) : null,
      label:
          '${album.name}, ${Fmt.count(album.count, 'item')}'
          '${pinned ? ', pinned' : ''}${readingLabel(progress)}',
      name: album.name,
      count: Fmt.count(album.count, 'item'),
      onTap: selecting
          ? () => ref.read(selectionProvider.notifier).toggle(album.id)
          : shelved
          ? () => openChapter(context, ref, album)
          : () => context.push('/albums/folder/${album.id}'),
      onLongPress: hold,
      picture: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (cover != null)
            AnimatedSwitcher(
              duration: AppMotion.medium,
              // The default layout centres the child at its own size, which
              // letterboxed portrait and landscape covers instead of filling
              // the square.
              layoutBuilder: (Widget? current, List<Widget> old) => Stack(
                fit: StackFit.expand,
                children: <Widget>[...old, ?current],
              ),
              // A finished chapter's cover fades back, as read mail does.
              child: AnimatedOpacity(
                key: ValueKey<String>(cover.id),
                opacity: read ? 0.55 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.medium,
                child: _coverImage(cover),
              ),
            ),
          if (pinned) const _PinBadge(),
          ReadingMarks(
            progress: progress,
            right: pinned ? 24 + AppSpacing.xs : 0,
          ),
        ],
      ),
    );
  }
}

class EmptyAlbumTile extends ConsumerWidget {
  const EmptyAlbumTile({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    // A placeholder can't be selected; while selecting it does nothing.
    final bool selecting = ref
        .watch(selectionProvider)
        .isActiveFor(albumsSelectionOwner);
    void open() {
      if (selecting) return;
      context.push(
        Uri(
          path: '/albums/empty',
          queryParameters: <String, String>{'name': name},
        ).toString(),
      );
    }

    return _Tile(
      label: '$name, empty album',
      name: name,
      count: 'Empty',
      onTap: open,
      onLongPress: () {
        AppHaptics.longPress();
        open();
      },
      picture: Icon(CupertinoIcons.rectangle_stack, color: cs.onSurfaceVariant),
    );
  }
}

/// Up to four of a gallery's albums' covers, two by two.
class GalleryMosaic extends ConsumerWidget {
  const GalleryMosaic({super.key, required this.albums});

  /// The gallery's albums, in its order.
  final List<Album> albums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AlbumPrefs prefs =
        ref.watch(albumPrefsProvider).value ?? const AlbumPrefs();
    if (albums.isEmpty) {
      return Icon(
        CupertinoIcons.rectangle_stack_badge_plus,
        color: cs.onSurfaceVariant,
      );
    }
    return GridView.count(
      crossAxisCount: 2,
      mainAxisSpacing: 2,
      crossAxisSpacing: 2,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: <Widget>[
        for (int i = 0; i < 4; i++)
          ColoredBox(
            color: cs.surfaceContainerHighest,
            child: switch (i < albums.length
                ? albumCover(ref, albums[i], prefs)
                : null) {
              final AssetEntity cover => _coverImage(cover),
              null => const SizedBox.shrink(),
            },
          ),
      ],
    );
  }
}

class GalleryTile extends ConsumerWidget {
  const GalleryTile({
    super.key,
    required this.gallery,
    required this.albums,
    required this.onSelect,
  });

  final Gallery gallery;

  /// Its albums that are on the phone, in the gallery's order.
  final List<Album> albums;

  /// Starts selecting with this gallery ticked; see [AlbumTile.onSelect].
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool pinned =
        (ref.watch(albumPrefsProvider).value ?? const AlbumPrefs()).pinned
            .contains(gallery.id);
    // A shelf counts its series and leads its cover with one chapter of
    // each, then later chapters, so a single series fills all four squares.
    final String? folder = gallery.folder;
    final Shelf? shelf = folder == null ? null : shelve(folder, albums);
    final bool shelved = shelf != null && shelf.series.isNotEmpty;
    final List<Album> faces = shelved ? _shelfFaces(shelf) : albums;
    final String count = shelved
        ? '${shelf.series.length} series'
        : Fmt.count(albums.length, 'album');
    Future<void> hold() async {
      final Object? choice = await showLiftMenu<Object>(
        context,
        from: _square(context),
        fromRadius: AppRadii.md,
        aspectRatio: 1,
        preview: GalleryMosaic(albums: faces),
        actions: <LiftAction<Object>>[
          const LiftAction<Object>(
            _select,
            'Select',
            CupertinoIcons.checkmark_circle,
          ),
          for (final GalleryOption o in GalleryOption.values)
            LiftAction<Object>(
              o,
              o.labelFor(pinned: pinned),
              o.iconFor(pinned: pinned),
            ),
        ],
      );
      if (choice == null || !context.mounted) return;
      if (choice == _select) return onSelect();
      await runGalleryOption(context, ref, gallery, choice as GalleryOption);
    }

    final SelectionState sel = ref.watch(selectionProvider);
    final bool selecting = sel.isActiveFor(albumsSelectionOwner);
    return _Tile(
      id: gallery.id,
      selected: selecting ? sel.ids.contains(gallery.id) : null,
      label: '${gallery.name}, gallery of $count${pinned ? ', pinned' : ''}',
      name: gallery.name,
      count: count,
      onTap: selecting
          ? () => ref.read(selectionProvider.notifier).toggle(gallery.id)
          : () => context.push(galleryLocation(gallery.id)),
      onLongPress: hold,
      picture: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          GalleryMosaic(albums: faces),
          if (pinned) const _PinBadge(),
        ],
      ),
    );
  }
}

/// A series on a comics shelf: its first chapter's cover, how many
/// chapters it has and how many are read, with a tick once all are and a
/// bar while some are. It opens its chapters at [location].
class SeriesTile extends ConsumerWidget {
  const SeriesTile({
    super.key,
    required this.name,
    required this.series,
    required this.chapters,
    required this.location,
  });

  final String name;

  /// The series' folder, as a [readingKey].
  final String series;

  final List<Album> chapters;
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlbumPrefs prefs =
        ref.watch(albumPrefsProvider).value ?? const AlbumPrefs();
    final Map<String, ChapterProgress> reading =
        ref.watch(readingProgressProvider).value ??
        const <String, ChapterProgress>{};
    int read = 0;
    double part = 0;
    for (final Album a in chapters) {
      final String? key = albumKey(a);
      final ChapterProgress? p = key == null ? null : reading[key];
      if (p == null) continue;
      if (p.read) {
        read++;
      } else {
        part += p.fraction;
      }
    }
    final int n = chapters.length;
    final bool done = n > 0 && read == n;
    final String state = done ? 'all read' : (read > 0 ? '$read read' : '');
    final String count = Fmt.count(n, 'chapter');
    final bool selecting = ref
        .watch(selectionProvider)
        .isActiveFor(albumsSelectionOwner);
    final AssetEntity? cover = n == 0
        ? null
        : albumCover(ref, chapters.first, prefs);
    return _Tile(
      label: '$name, series of $count${state.isEmpty ? '' : ', $state'}',
      name: name,
      count: state.isEmpty ? count : '$count · $state',
      // A series can't be selected; while selecting it does nothing.
      onTap: () {
        if (!selecting) context.push(location);
      },
      picture: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (cover != null) _coverImage(cover),
          ReadingMarks.series(
            read: done,
            fraction: read + part == 0 ? null : (read + part) / n,
          ),
        ],
      ),
    );
  }
}

/// Up to four albums for a shelf's cover, taking each pile (a series, or
/// one plain album) in turn: first chapters first, then second ones.
List<Album> _shelfFaces(Shelf shelf) {
  final List<List<Album>> piles = <List<Album>>[
    ...shelf.series.values,
    for (final Album a in shelf.albums) <Album>[a],
  ];
  final List<Album> faces = <Album>[];
  for (int i = 0; faces.length < 4; i++) {
    final int before = faces.length;
    for (final List<Album> pile in piles) {
      if (faces.length < 4 && i < pile.length) faces.add(pile[i]);
    }
    if (faces.length == before) break;
  }
  return faces;
}

/// Where gallery [id]'s page lives, or with [series] the page of that
/// series on its shelf.
String galleryLocation(String id, {String? series}) {
  final String page = '/albums/gallery/${Uri.encodeComponent(id)}';
  return series == null
      ? page
      : '$page?series=${Uri.encodeQueryComponent(series)}';
}

/// A grid of placeholder tiles the size of real ones, while albums load.
class AlbumGridSkeleton extends StatelessWidget {
  const AlbumGridSkeleton({super.key, required this.top});

  /// Space above the first row, where the real grid starts.
  final double top;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int columns = albumColumns(context);
    return Skeletonizer(
      enabled: true,
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(AppSpacing.lg, top, AppSpacing.lg, 0),
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: AppSpacing.md,
          mainAxisSpacing: AppSpacing.lg,
          mainAxisExtent: albumTileExtent(context, columns),
        ),
        itemCount: 9,
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Album name',
              maxLines: 1,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const Text(
              '000 items',
              maxLines: 1,
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
