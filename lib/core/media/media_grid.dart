import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../format/formatters.dart';
import '../haptics/app_haptics.dart';
import '../selection/selection.dart';
import '../theme/app_tokens.dart';
import '../widgets/entrance.dart';
import '../widgets/lift_menu.dart';
import 'grid_geometry.dart';
import 'grouping.dart';
import 'media_tile.dart';
import '../widgets/bottom_bar_space.dart';
import '../widgets/scroll_handle.dart';

class _TileTag {
  const _TileTag(this.index);
  final int index;
}

/// A grouped, zoomable media grid.
///
/// Tap opens an item. Press and hold lifts it into a preview with a menu of
/// the [selectionActions] for that one item, plus Select. While selecting
/// (from that menu or the page's Select button), press and hold then drag
/// selects the whole range passed over. Two
/// fingers pinching step between [GridLevel]s; the item at the top stays in
/// place across the change.
/// Keeps a grid on [item]: scrolls so its tile is in full view, if it is
/// not already. Given to whatever the grid opens.
typedef RevealItem = void Function(AssetEntity item);

class MediaGrid extends ConsumerStatefulWidget {
  const MediaGrid({
    super.key,
    required this.items,
    required this.level,
    required this.heroPrefix,
    required this.onOpen,
    this.onLevelChanged,
    this.selectionOwner,
    this.selectionActions,
    this.grouped = true,
    this.orderLabel,
    this.header,
    this.overlayTop = 0,
    this.animateIn = false,
    this.lead,
    this.sizes,
  });

  final List<AssetEntity> items;
  final GridLevel level;
  final String heroPrefix;

  /// Opens the item at [index]. [reveal] keeps the grid on whichever item
  /// the viewer moves to, so closing it lands on that item's tile.
  final void Function(int index, RevealItem reveal) onOpen;
  final ValueChanged<GridLevel>? onLevelChanged;
  final String? selectionOwner;
  final List<SelectionAction> Function()? selectionActions;

  /// False for albums sorted by name or size, where date headings mislead.
  final bool grouped;

  /// For a grid not grouped by date, what the scroll handle says over an
  /// item (its place, its length) and the mark it belongs to; null leaves
  /// such a grid without a handle.
  final HandleLabel Function(AssetEntity item, int index, int count)?
  orderLabel;

  /// Scrolls in above the first group (a large title). Its height is
  /// measured after layout so scroll offsets can be mapped past it.
  final Widget? header;

  /// Rows of tiles slide up as the page opens (needs an [EntranceScope]
  /// above). For pages the user opened, never for the tab timelines.
  final bool animateIn;

  /// Height of a bar floating over the grid's top edge; the scrubber and
  /// drag-select auto-scroll stay below it.
  final double overlayTop;

  /// In a grid grouped by date, the first [count] items gathered under
  /// their own heading before the dates (an album's favourites).
  final ({int count, String label})? lead;

  /// File sizes by id, given when the list is sorted by size so each tile
  /// shows its own; null shows none.
  final Map<String, int>? sizes;

  @override
  ConsumerState<MediaGrid> createState() => _MediaGridState();
}

class _MediaGridState extends ConsumerState<MediaGrid> {
  ScrollController _scroll = ScrollController();
  double _headerExtent = 0;
  GridGeometry? _geometry;
  int? _anchorItem;

  // Drag-select.
  int? _dragAnchor;
  Set<String> _dragBase = <String>{};
  Timer? _autoScroll;
  Offset? _lastDragGlobal;

  // Pinch.
  final Map<int, Offset> _pointers = <int, Offset>{};
  double? _pinchStart;
  bool _pinchStepped = false;

  @override
  void didUpdateWidget(MediaGrid old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level && _geometry != null) {
      final double offset = _scroll.hasClients ? _scroll.offset : 0;
      _anchorItem = _geometry!.itemAt(_gridOffset(offset));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _autoScroll?.cancel();
    super.dispose();
  }

  /// A scroll offset measured from the first group instead of the header.
  double _gridOffset(double offset) =>
      (offset - _headerExtent).clamp(0, double.infinity).toDouble();

  /// How many items open the grid under [MediaGrid.lead]'s heading.
  int get _leadCount => widget.grouped
      ? (widget.lead?.count ?? 0).clamp(0, widget.items.length)
      : 0;

  List<MediaGroup<AssetEntity>> get _groups {
    if (!widget.grouped) {
      return <MediaGroup<AssetEntity>>[
        MediaGroup<AssetEntity>('', widget.items),
      ];
    }
    final int n = _leadCount;
    return <MediaGroup<AssetEntity>>[
      if (n > 0)
        MediaGroup<AssetEntity>(widget.lead!.label, widget.items.sublist(0, n)),
      ...groupByDate(
        widget.items.sublist(n),
        (AssetEntity e) => e.createDateTime,
        widget.level,
      ),
    ];
  }

  /// The handle's label over group [g]: the lead group's heading, or the
  /// date of a date group.
  HandleLabel _groupLabel(List<MediaGroup<AssetEntity>> groups, int g) {
    final bool lead = _leadCount > 0;
    if (lead && g == 0) return HandleLabel(groups.first.label);
    return _dateLabel(
      groups[g],
      oneYear: _oneYear(lead ? groups.sublist(1) : groups),
    );
  }

  // ---- scroll handle -------------------------------------------------------

  static bool _oneYear(List<MediaGroup<AssetEntity>> groups) =>
      groups.isEmpty ||
      groups.first.items.first.createDateTime.year ==
          groups.last.items.first.createDateTime.year;

  /// The handle's label for a date group: the month large and its year
  /// under it, the year alone at Years, the day and date at Days. The mark
  /// is the year, or the month when everything is in one year.
  HandleLabel _dateLabel(
    MediaGroup<AssetEntity> group, {
    required bool oneYear,
  }) {
    final DateTime d = group.items.first.createDateTime;
    final String month = Fmt.months[d.month - 1];
    final String mark = oneYear ? month : '${d.year}';
    return switch (widget.level) {
      GridLevel.years => HandleLabel('${d.year}', mark: mark),
      GridLevel.days => HandleLabel(
        Fmt.weekdays[d.weekday - 1],
        secondary: Fmt.date(d),
        mark: mark,
      ),
      GridLevel.months ||
      GridLevel.all => HandleLabel(month, secondary: '${d.year}', mark: mark),
    };
  }

  /// Where each year (or month, within one year) starts, to line the track.
  List<HandleMark> _dateMarks(
    List<MediaGroup<AssetEntity>> groups,
    GridGeometry geo,
  ) {
    final List<HandleMark> marks = <HandleMark>[];
    String? last;
    for (int g = 0; g < groups.length; g++) {
      final String? mark = _groupLabel(groups, g).mark;
      if (mark == null || mark == last) continue;
      last = mark;
      marks.add(HandleMark(_headerExtent + geo.groupTop(g), mark));
    }
    return marks;
  }

  HandleLabel _orderLabelAt(int index) =>
      widget.orderLabel!(widget.items[index], index, widget.items.length);

  /// Where each step of an ungrouped order (a length band) starts.
  List<HandleMark> _orderMarks(GridGeometry geo) {
    final List<HandleMark> marks = <HandleMark>[];
    String? last;
    for (int i = 0; i < widget.items.length; i++) {
      final String? mark = _orderLabelAt(i).mark;
      if (mark == null || mark == last) continue;
      last = mark;
      marks.add(HandleMark(_headerExtent + geo.offsetOf(i), mark));
    }
    return marks;
  }

  // ---- selection -----------------------------------------------------------

  bool get _canSelect =>
      widget.selectionOwner != null && widget.selectionActions != null;

  int? _indexAt(Offset global) {
    final BoxHitTestResult result = BoxHitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      global,
      View.of(context).viewId,
    );
    for (final HitTestEntry<HitTestTarget> e in result.path) {
      final HitTestTarget t = e.target;
      if (t is RenderMetaData && t.metaData is _TileTag) {
        return (t.metaData as _TileTag).index;
      }
    }
    return null;
  }

  /// Lifts the tile at [tileContext] into a preview with its menu, then
  /// runs what was chosen on that one item.
  Future<void> _preview(int index, BuildContext tileContext) async {
    final AssetEntity e = widget.items[index];
    final RenderBox box = tileContext.findRenderObject()! as RenderBox;
    final List<SelectionAction> actions = widget.selectionActions!();
    final bool sized = e.orientatedWidth > 0 && e.orientatedHeight > 0;
    final Object? choice = await showLiftMenu<Object>(
      context,
      from: box.localToGlobal(Offset.zero) & box.size,
      aspectRatio: sized ? e.orientatedWidth / e.orientatedHeight : 1,
      preview: _Preview(asset: e),
      actions: <LiftAction<Object>>[
        for (final SelectionAction a in actions.where(
          (SelectionAction a) => !a.destructive,
        ))
          LiftAction<Object>(a, a.label, a.icon),
        const LiftAction<Object>(
          _startSelecting,
          'Select',
          CupertinoIcons.checkmark_circle,
        ),
        for (final SelectionAction a in actions.where(
          (SelectionAction a) => a.destructive,
        ))
          LiftAction<Object>(a, a.label, a.icon, destructive: true),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice is SelectionAction) {
      await choice.run(context, <String>{e.id});
    } else {
      ref.read(selectionProvider.notifier)
        ..start(widget.selectionOwner!, actions)
        ..setIds(<String>{e.id});
    }
  }

  static const String _startSelecting = 'select';

  void _onLongPressStart(
    int index,
    LongPressStartDetails d,
    BuildContext tileContext,
  ) {
    if (!_canSelect) return;
    final SelectionNotifier sel = ref.read(selectionProvider.notifier);
    final SelectionState state = ref.read(selectionProvider);
    final String id = widget.items[index].id;
    if (!state.isActiveFor(widget.selectionOwner!)) {
      _preview(index, tileContext);
      return;
    }
    _dragBase = Set<String>.of(ref.read(selectionProvider).ids)..add(id);
    _dragAnchor = index;
    sel.setIds(_dragBase);
    AppHaptics.longPress();
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
    if (_dragAnchor == null) return;
    _lastDragGlobal = d.globalPosition;
    _selectTo(d.globalPosition);
    _autoScroll ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _edgeScroll(),
    );
  }

  void _selectTo(Offset global) {
    final int? i = _indexAt(global);
    if (i == null || _dragAnchor == null) return;
    final int a = i < _dragAnchor! ? i : _dragAnchor!;
    final int b = i < _dragAnchor! ? _dragAnchor! : i;
    final Set<String> next = Set<String>.of(_dragBase);
    for (int k = a; k <= b; k++) {
      next.add(widget.items[k].id);
    }
    final int before = ref.read(selectionProvider).ids.length;
    if (next.length != before) {
      ref.read(selectionProvider.notifier).setIds(next);
      if (next.length > before) AppHaptics.tick();
    }
  }

  void _edgeScroll() {
    final Offset? g = _lastDragGlobal;
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (g == null || box == null || !_scroll.hasClients) return;
    final double y = box.globalToLocal(g).dy;
    const double zone = 80;
    double delta = 0;
    final double top = widget.overlayTop;
    if (y < top + zone) delta = -(top + zone - y) / 4;
    if (y > box.size.height - zone - AppNavMetrics.height) {
      delta = (y - (box.size.height - zone - AppNavMetrics.height)) / 4;
    }
    if (delta == 0) return;
    final ScrollPosition p = _scroll.position;
    _scroll.jumpTo(
      (p.pixels + delta).clamp(p.minScrollExtent, p.maxScrollExtent),
    );
    _selectTo(g);
  }

  void _onLongPressEnd() {
    _dragAnchor = null;
    _autoScroll?.cancel();
    _autoScroll = null;
    _lastDragGlobal = null;
  }

  void _onTap(int index) {
    final SelectionState state = ref.read(selectionProvider);
    if (_canSelect && state.isActiveFor(widget.selectionOwner!)) {
      final SelectionNotifier sel = ref.read(selectionProvider.notifier);
      sel.toggle(widget.items[index].id);
      return;
    }
    widget.onOpen(index, _reveal);
  }

  /// Scrolls, out of sight behind the viewer, so [item]'s tile is fully on
  /// screen between the bar at the top and the one at the bottom, centred
  /// if it had to move. Swiping through a viewer used to leave the grid
  /// where it was opened, so the photo closed into nothing and the grid
  /// showed the first photo's place, not the last.
  void _reveal(AssetEntity item) {
    final GridGeometry? geo = _geometry;
    if (!mounted || geo == null || !_scroll.hasClients) return;
    final int i = widget.items.indexWhere((AssetEntity e) => e.id == item.id);
    if (i < 0) return;
    final ScrollPosition p = _scroll.position;
    final double top = _headerExtent + geo.tileTop(i);
    final double above = widget.overlayTop;
    final double below = bottomClearance(context);
    final double shown = p.viewportDimension - above - below;
    if (top >= p.pixels + above && top + geo.tile <= p.pixels + above + shown) {
      return;
    }
    _scroll.jumpTo(
      (top - above - (shown - geo.tile) / 2).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
    );
  }

  // ---- pinch ---------------------------------------------------------------

  double? _spread() {
    if (_pointers.length < 2) return null;
    final List<Offset> p = _pointers.values.take(2).toList();
    return (p[0] - p[1]).distance;
  }

  void _pointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      _pinchStart = _spread();
      _pinchStepped = false;
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final double? now = _spread();
    if (now == null || _pinchStart == null || _pinchStepped) return;
    if (widget.onLevelChanged == null) return;
    final double ratio = now / _pinchStart!;
    int delta = 0;
    if (ratio > 1.3) delta = 1;
    if (ratio < 0.77) delta = -1;
    if (delta == 0) return;
    final GridLevel next = widget.level.step(delta);
    _pinchStepped = true;
    if (next != widget.level) {
      AppHaptics.tick();
      widget.onLevelChanged!(next);
    }
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) _pinchStart = null;
  }

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final SelectionState sel = ref.watch(selectionProvider);
    final bool selecting =
        widget.selectionOwner != null &&
        sel.isActiveFor(widget.selectionOwner!);
    final List<MediaGroup<AssetEntity>> groups = _groups;
    final double bottom = bottomClearance(context);
    final TextScaler headingScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.4);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final int columns = widget.level.columnsFor(c.maxWidth);
        final GridGeometry geo = GridGeometry(
          width: c.maxWidth,
          columns: columns,
          groupSizes: <int>[
            for (final MediaGroup<AssetEntity> g in groups) g.items.length,
          ],
          headerExtent: widget.grouped ? 44 : 0,
        );
        _geometry = geo;
        if (_anchorItem != null) {
          final double target =
              geo.offsetOf(_anchorItem!) +
              (_anchorItem! == 0 ? 0 : _headerExtent);
          _anchorItem = null;
          // The outgoing grid still animates out on the old controller, so it
          // is disposed only after the switch finishes.
          final ScrollController old = _scroll;
          _scroll = ScrollController(initialScrollOffset: target);
          Future<void>.delayed(AppMotion.long, old.dispose);
        }

        int flat = 0;
        final List<Widget> slivers = <Widget>[
          if (widget.header != null)
            SliverToBoxAdapter(
              child: _MeasureHeight(
                onHeight: (double h) => _headerExtent = h,
                child: widget.header!,
              ),
            ),
        ];
        for (final MediaGroup<AssetEntity> g in groups) {
          final int start = flat;
          if (widget.grouped) {
            slivers.add(
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Text(
                      g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: headingScaler,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          slivers.add(
            SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: g.items.length,
              itemBuilder: (BuildContext context, int i) {
                final int index = start + i;
                final AssetEntity e = g.items[i];
                final Widget tile = MetaData(
                  metaData: _TileTag(index),
                  behavior: HitTestBehavior.opaque,
                  // The Builder gives the long-press this tile's own box,
                  // which is where its preview lifts from.
                  child: Builder(
                    builder: (BuildContext tileContext) => GestureDetector(
                      onTap: () => _onTap(index),
                      onLongPressStart: _canSelect
                          ? (LongPressStartDetails d) =>
                                _onLongPressStart(index, d, tileContext)
                          : null,
                      onLongPressMoveUpdate: _canSelect
                          ? _onLongPressMove
                          : null,
                      onLongPressEnd: _canSelect
                          ? (_) => _onLongPressEnd()
                          : null,
                      onLongPressCancel: _canSelect ? _onLongPressEnd : null,
                      child: MediaTile(
                        key: ValueKey<String>(e.id),
                        asset: e,
                        heroTag: '${widget.heroPrefix}-${e.id}',
                        selecting: selecting,
                        selected: selecting && sel.ids.contains(e.id),
                        size: widget.sizes == null
                            ? null
                            : widget.sizes![e.id] ?? 0,
                      ),
                    ),
                  ),
                );
                return widget.animateIn
                    ? SlideUpIn(index: index ~/ columns, child: tile)
                    : tile;
              },
            ),
          );
          flat += g.items.length;
        }
        slivers.add(SliverToBoxAdapter(child: SizedBox(height: bottom)));

        final Widget scroll = CustomScrollView(
          key: ValueKey<GridLevel>(widget.level),
          controller: _scroll,
          slivers: slivers,
        );

        return Listener(
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _pointerUp,
          onPointerCancel: _pointerUp,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: AppMotion.medium,
                  switchInCurve: AppMotion.decelerate,
                  switchOutCurve: AppMotion.accelerate,
                  transitionBuilder: (Widget child, Animation<double> a) =>
                      FadeTransition(
                        opacity: a,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.96, end: 1).animate(a),
                          child: child,
                        ),
                      ),
                  child: scroll,
                ),
              ),
              if (widget.grouped || widget.orderLabel != null)
                Positioned(
                  top: widget.overlayTop,
                  right: 0,
                  bottom: bottom - AppSpacing.lg,
                  child: widget.grouped
                      ? ScrollHandle(
                          controller: _scroll,
                          semanticLabel: 'Scroll by date',
                          labelAt: (double offset) => groups.isEmpty
                              ? HandleLabel.none
                              : _groupLabel(
                                  groups,
                                  geo.groupAt(_gridOffset(offset)),
                                ),
                          marks: () => _dateMarks(groups, geo),
                        )
                      : ScrollHandle(
                          controller: _scroll,
                          semanticLabel: 'Scroll through this album',
                          labelAt: (double offset) => widget.items.isEmpty
                              ? HandleLabel.none
                              : _orderLabelAt(geo.itemAt(_gridOffset(offset))),
                          marks: () => _orderMarks(geo),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Reports its child's height after each layout, without rebuilding anything.
class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, required Widget super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// A held item's preview: the grid thumbnail at once, a sharper one over it
/// when decoded. Both fill the frame, which ends at the item's own shape.
class _Preview extends StatelessWidget {
  const _Preview({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    Widget image(int px) => Image(
      image: AssetEntityImageProvider(
        asset,
        isOriginal: false,
        thumbnailSize: ThumbnailSize.square(px),
      ),
      fit: BoxFit.cover,
      gaplessPlayback: true,
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[image(384), image(1024)],
      ),
    );
  }
}
