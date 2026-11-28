import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/format/formatters.dart';
import '../../../core/media/grid_skeleton.dart';
import '../../../core/media/grouping.dart';
import '../../../core/media/media_access_gate.dart';
import '../../../core/media/media_grid.dart';
import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/media_sort.dart';
import '../../../core/media/selection_actions.dart';
import '../../../core/selection/selection.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/large_title_scaffold.dart';
import '../../../core/widgets/sort_sheet.dart';
import '../../viewer/presentation/viewer_screen.dart';
import '../data/library_sort.dart';

enum LibraryKind {
  photos(MediaKind.photos, 'Photos'),
  videos(MediaKind.videos, 'Videos');

  const LibraryKind(this.media, this.title);
  final MediaKind media;
  final String title;
}

/// The Photos or Videos tab: every item of that kind, newest first unless
/// the tab has been given another order.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, required this.kind});

  final LibraryKind kind;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with SingleTickerProviderStateMixin {
  GridLevel _level = GridLevel.all;
  List<AssetEntity> _items = const <AssetEntity>[];

  /// The page colour drawn over the tiles (not the title) while the order
  /// changes: the old order fades out, the new one fades in from its top.
  late final AnimationController _curtain;
  double _curtainTop = 0;
  final GlobalKey _header = GlobalKey();
  final GlobalKey _page = GlobalKey();

  String get _owner => widget.kind.name;

  MediaSort _sortOf(AsyncValue<Map<MediaKind, MediaSort>> sorts) =>
      sorts.value?[widget.kind.media] ?? MediaSort.standard;

  @override
  void initState() {
    super.initState();
    _curtain = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _curtain.dispose();
    super.dispose();
  }

  Future<void> _pickSort() async {
    final MediaSort current = _sortOf(ref.read(librarySortProvider));
    final List<MediaSortBy> choices = sortChoicesFor(widget.kind.media);
    final SortPick? next = await pickSort(
      context,
      title: 'Sort',
      labels: <String>[for (final MediaSortBy b in choices) b.label],
      directions: <(String, String)>[
        for (final MediaSortBy b in choices) b.directions,
      ],
      by: choices.indexOf(current.by).clamp(0, choices.length - 1),
      reversed: current.reversed,
      option: SortOption(
        'Favourites first',
        footer: 'Favourites sit at the top, like a pinned album.',
        value: current.favouritesFirst,
      ),
    );
    if (next == null || !mounted) return;
    final MediaSort sort = MediaSort(
      choices[next.by],
      reversed: next.reversed,
      favouritesFirst: next.option,
    );
    if (sort.encode() == current.encode()) return;
    final bool still = MediaQuery.disableAnimationsOf(context);
    final RenderBox? header =
        _header.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? body =
        _page.currentContext?.findRenderObject() as RenderBox?;
    if (header != null && body != null) {
      final double bottom = header
          .localToGlobal(Offset(0, header.size.height), ancestor: body)
          .dy;
      _curtainTop = bottom.clamp(0, body.size.height);
    }
    if (!still) {
      await _curtain.animateTo(
        1,
        duration: AppMotion.short,
        curve: Curves.easeIn,
      );
    }
    final MediaKind kind = widget.kind.media;
    await ref.read(librarySortProvider.notifier).set(kind, sort);
    // The curtain stays until the new order, and its sizes, are ready.
    await ref.read(sortedLibraryProvider(kind).future);
    if (sort.by == MediaSortBy.size) await ref.read(mediaSizesProvider.future);
    if (!mounted || still) return;
    await _curtain.animateTo(
      0,
      duration: AppMotion.medium,
      curve: Curves.easeOut,
    );
  }

  List<SelectionAction> _actions() => mediaSelectionActions(
    ref,
    () => _items,
    onViewAlbum: (String name) async {
      final List<Album> albums = await ref.read(albumsProvider.future);
      final Album? a = albums.where((Album x) => x.name == name).firstOrNull;
      if (!mounted) return;
      context.go(a == null ? '/albums' : '/albums/folder/${a.id}');
    },
  );

  @override
  Widget build(BuildContext context) {
    final SelectionState sel = ref.watch(selectionProvider);
    final bool selecting = sel.isActiveFor(_owner);
    final SelectionNotifier selection = ref.read(selectionProvider.notifier);
    final List<AssetEntity>? loaded = ref
        .watch(sortedLibraryProvider(widget.kind.media))
        .value;
    final int? count = loaded?.length;
    final bool photos = widget.kind == LibraryKind.photos;
    final int n = sel.ids.length;
    final MediaSort sort = _sortOf(ref.watch(librarySortProvider));
    final bool usual = sort.by == MediaSortBy.taken && !sort.reversed;
    final String order = sort.reversed
        ? sort.by.directions.$2
        : sort.by.directions.$1;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) selection.clear();
      },
      child: LargeTitleScaffold(
        title: widget.kind.title,
        // Always present, so the title block keeps its height while loading.
        subtitle: count == null
            ? ''
            : '${Fmt.count(count, photos ? 'photo' : 'video')}'
                  '${usual ? '' : ' · $order'}',
        barTitle: selecting ? (n == 0 ? 'Select items' : '$n selected') : null,
        // Collapsed, the bar still says the tab is in another order.
        barSubtitle: selecting || usual ? null : order,
        leading: selecting
            ? BarButton.text(
                label: 'Select all',
                onPressed: () => selection.setIds(
                  _items.map((AssetEntity e) => e.id).toSet(),
                ),
              )
            : null,
        trailing: selecting
            ? <Widget>[
                BarButton.text(
                  label: 'Done',
                  prominent: true,
                  onPressed: selection.clear,
                ),
              ]
            : <Widget>[
                BarButton.text(
                  label: 'Select',
                  onPressed: (loaded?.isEmpty ?? true)
                      ? null
                      : () => selection.start(_owner, _actions()),
                ),
                _SortButton(
                  sorted: !usual || sort.favouritesFirst,
                  onPressed: (loaded?.isEmpty ?? true) ? null : _pickSort,
                ),
              ],
        body: (BuildContext context, Widget header) =>
            MediaAccessGate(header: header, builder: _body),
      ),
    );
  }

  Widget _body(Widget header) {
    final AsyncValue<List<AssetEntity>> items = ref.watch(
      sortedLibraryProvider(widget.kind.media),
    );
    final MediaSort sort = _sortOf(ref.watch(librarySortProvider));
    final Map<String, int>? sizes = sort.by == MediaSortBy.size
        ? ref.watch(mediaSizesProvider).value
        : null;
    Widget headed(Widget state) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        Expanded(child: state),
      ],
    );
    return items.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => headed(GridSkeleton(level: _level)),
      error: (_, _) => headed(
        EmptyState(
          icon: CupertinoIcons.exclamationmark_circle,
          title: 'Couldn\'t load your ${widget.kind.title.toLowerCase()}',
          message: 'Something went wrong reading the photo library.',
          actionLabel: 'Try again',
          onAction: () => ref.invalidate(libraryProvider(widget.kind.media)),
        ),
      ),
      data: (List<AssetEntity> list) {
        if (list.isEmpty) {
          final bool photos = widget.kind == LibraryKind.photos;
          return headed(
            EmptyState(
              icon: photos
                  ? CupertinoIcons.photo_on_rectangle
                  : CupertinoIcons.play_rectangle,
              title: photos ? 'No photos yet' : 'No videos yet',
              message: photos
                  ? 'Photos you take or import appear here.'
                  : 'Videos you record or import appear here.',
            ),
          );
        }
        _items = list;
        final Widget grid = MediaGrid(
          // A new order opens at its top, under the curtain.
          key: ValueKey<String>(sort.encode()),
          items: list,
          level: _level,
          grouped: sort.groupsByDate,
          lead: sort.favouritesFirst
              ? (
                  count: list.takeWhile((AssetEntity e) => e.isFavorite).length,
                  label: 'Favourites',
                )
              : null,
          orderLabel: sortHandleLabel(
            sort.by,
            sizes: sizes ?? const <String, int>{},
          ),
          sizes: sizes,
          header: KeyedSubtree(key: _header, child: header),
          overlayTop: MediaQuery.paddingOf(context).top + kBarHeight,
          heroPrefix: widget.kind.name,
          selectionOwner: _owner,
          selectionActions: _actions,
          onLevelChanged: (GridLevel l) => setState(() => _level = l),
          onOpen: (int index, RevealItem reveal) => context.push(
            '/viewer',
            extra: ViewerArgs(
              items: list,
              index: index,
              heroPrefix: widget.kind.name,
              onShow: reveal,
            ),
          ),
        );
        return Stack(
          key: _page,
          fit: StackFit.expand,
          children: <Widget>[
            grid,
            Positioned(
              top: _curtainTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: _curtain,
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The Sort bar button. A dot shows while the tab is in another order or
/// keeps its favourites first, so a changed tab is never taken for the
/// usual one.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.sorted, required this.onPressed});

  final bool sorted;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: <Widget>[
      BarButton.icon(
        icon: CupertinoIcons.arrow_up_arrow_down,
        tooltip: sorted ? 'Sort, changed' : 'Sort',
        onPressed: onPressed,
      ),
      Positioned(
        top: 7,
        right: 5,
        child: IgnorePointer(
          child: AnimatedScale(
            scale: sorted ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.short,
            curve: Curves.easeOutBack,
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
