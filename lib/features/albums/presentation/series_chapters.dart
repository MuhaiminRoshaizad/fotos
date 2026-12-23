import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/selection/sweep_select.dart';
import '../../../core/selection/selection.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/reading_progress.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/bottom_bar_space.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entrance.dart';
import 'album_selection.dart';
import 'album_tiles.dart';
import 'continue_reading.dart';

/// Which of a series' chapters its page shows.
enum ChapterTab {
  unread('Unread'),
  read('Read');

  const ChapterTab(this.label);
  final String label;
}

/// [chapters] of [series] (a readingKey), in reading order, split by
/// whether each is finished: unread in reading order, read with the latest
/// chapter first.
({List<Album> unread, List<Album> read}) splitChapters(
  Map<String, ChapterProgress> progress,
  String series,
  List<Album> chapters,
) {
  final List<Album> unread = <Album>[];
  final List<Album> read = <Album>[];
  for (final Album a in chapters) {
    ((progress['$series/${a.name}']?.read ?? false) ? read : unread).add(a);
  }
  return (unread: unread, read: read.reversed.toList());
}

/// A series' chapters on its page, under an Unread | Read switch. It opens
/// on Unread every time, so the next chapter is always the first tile, and
/// finished chapters move to Read as they are finished.
class SeriesChapters extends ConsumerStatefulWidget {
  const SeriesChapters({
    super.key,
    required this.header,
    required this.series,
    required this.chapters,
  });

  final Widget header;

  /// The series' folder, as a readingKey.
  final String series;

  /// In reading order.
  final List<Album> chapters;

  @override
  ConsumerState<SeriesChapters> createState() => _SeriesChaptersState();
}

class _SeriesChaptersState extends ConsumerState<SeriesChapters> {
  /// What the switch shows, at once, so its thumb slides on the tap.
  ChapterTab _picked = ChapterTab.unread;

  /// What the grid shows: [_picked] once the old tiles have faded out.
  ChapterTab _shown = ChapterTab.unread;
  bool _fading = false;

  Future<void> _pick(ChapterTab next) async {
    if (next == _picked) return;
    setState(() => _picked = next);
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _shown = next);
      return;
    }
    setState(() => _fading = true);
    await Future<void>.delayed(AppMotion.short);
    if (!mounted) return;
    // After a second tap meanwhile, show where the switch ended up.
    setState(() {
      _shown = _picked;
      _fading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String series = widget.series;
    final ({List<Album> unread, List<Album> read}) split = splitChapters(
      ref.watch(readingProgressProvider).value ??
          const <String, ChapterProgress>{},
      series,
      widget.chapters,
    );
    final bool onUnread = _shown == ChapterTab.unread;
    final List<Album> shown = onUnread ? split.unread : split.read;
    final List<String> unreadKeys = <String>[
      for (final Album a in split.unread) '$series/${a.name}',
    ];
    final int columns = albumColumns(context);
    final String name = series.split('/').last;
    return EntranceScope(
      child: SweepSelect(
        active: ref.watch(selectionProvider).isActiveFor(albumsSelectionOwner),
        order: <String>[for (final Album a in shown) a.id],
        child: CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(child: widget.header),
            SliverToBoxAdapter(
              child: _TabSwitch(
                value: _picked,
                unread: split.unread.length,
                read: split.read.length,
                onChanged: _pick,
              ),
            ),
            SliverAnimatedOpacity(
              opacity: _fading ? 0 : 1,
              duration: _fading ? AppMotion.short : AppMotion.medium,
              curve: _fading ? Curves.easeIn : Curves.easeOut,
              sliver: SliverMainAxisGroup(
                slivers: <Widget>[
                  if (onUnread)
                    SliverToBoxAdapter(
                      child: SeriesContinue(
                        series: series,
                        chapters: widget.chapters,
                      ),
                    ),
                  if (!onUnread && shown.isNotEmpty)
                    const SliverToBoxAdapter(child: _ReadCaption()),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.sm),
                  ),
                  if (shown.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: onUnread
                          ? EmptyState(
                              icon: CupertinoIcons.checkmark_alt_circle,
                              title: 'You\'re up to date',
                              message:
                                  'New chapters extracted into $name show up '
                                  'here.',
                            )
                          : const EmptyState(
                              icon: CupertinoIcons.book,
                              title: 'Nothing read yet',
                              message: 'Chapters you finish move here.',
                            ),
                    )
                  else
                    AlbumGrid(
                      tiles: <Widget>[
                        for (final (int i, Album a) in shown.indexed)
                          SlideUpIn(
                            index: i ~/ columns,
                            child: AlbumTile(
                              key: ValueKey<String>(a.id),
                              album: a,
                              onSelect: () =>
                                  startAlbumSelection(ref, first: a.id),
                              earlier: onUnread
                                  ? unreadKeys.sublist(0, i)
                                  : const <String>[],
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(height: bottomClearance(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadCaption extends StatelessWidget {
  const _ReadCaption();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      AppSpacing.xs,
      AppSpacing.lg,
      0,
    ),
    child: Text(
      'Latest first. Hold a chapter to mark it unread.',
      style: TextStyle(
        fontSize: 13,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Unread | Read, each with its count, under the series' title.
class _TabSwitch extends StatelessWidget {
  const _TabSwitch({
    required this.value,
    required this.unread,
    required this.read,
    required this.onChanged,
  });

  final ChapterTab value;
  final int unread;
  final int read;
  final ValueChanged<ChapterTab> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      AppSpacing.xs,
      AppSpacing.lg,
      AppSpacing.xs,
    ),
    child: CupertinoSlidingSegmentedControl<ChapterTab>(
      groupValue: value,
      children: <ChapterTab, Widget>{
        for (final ChapterTab t in ChapterTab.values)
          t: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LiveCount(
              label: t.label,
              count: t == ChapterTab.unread ? unread : read,
            ),
          ),
      },
      onValueChanged: (ChapterTab? t) {
        if (t != null) onChanged(t);
      },
    ),
  );
}

/// "[label] [count]", the count rolling to each new value: up for more,
/// down for fewer. While anything covers the page (the reader opens on the
/// root navigator, above the page's own), the count waits and rolls once
/// the page is uncovered, so a chapter finished in the reader is seen
/// moving across.
class LiveCount extends StatefulWidget {
  const LiveCount({super.key, required this.label, required this.count});

  final String label;
  final int count;

  @override
  State<LiveCount> createState() => _LiveCountState();
}

class _LiveCountState extends State<LiveCount> {
  late int _seen = widget.count;
  bool _rising = true;

  /// The secondary animations of every route the page sits in, its own
  /// and each navigator's above it: each runs while a route covers it.
  List<Animation<double>> _covers = const <Animation<double>>[];

  bool get _covered => _covers.any(
    (Animation<double> a) => a.status != AnimationStatus.dismissed,
  );

  void _sync() {
    if (_covered) return;
    if (widget.count != _seen) _rising = widget.count > _seen;
    _seen = widget.count;
  }

  void _coverChanged(AnimationStatus _) {
    if (mounted) setState(_sync);
  }

  void _watch(List<Animation<double>> next) {
    for (final Animation<double> a in _covers) {
      a.removeStatusListener(_coverChanged);
    }
    _covers = next;
    for (final Animation<double> a in _covers) {
      a.addStatusListener(_coverChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final List<Animation<double>> covers = <Animation<double>>[];
    BuildContext at = context;
    while (true) {
      final Animation<double>? a = ModalRoute.of(at)?.secondaryAnimation;
      if (a != null) covers.add(a);
      final NavigatorState? nav = at.findAncestorStateOfType<NavigatorState>();
      if (nav == null) break;
      // The navigator's own context sits in the route above it.
      at = nav.context;
    }
    _watch(covers);
    _sync();
  }

  @override
  void didUpdateWidget(LiveCount old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _watch(const <Animation<double>>[]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Key now = ValueKey<int>(_seen);
    return Semantics(
      label: '${widget.label}, ${widget.count}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(widget.label),
          const SizedBox(width: 6),
          ClipRect(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.medium,
              switchInCurve: AppMotion.decelerate,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (Widget child, Animation<double> a) {
                // The new number comes in from below when rising; the old
                // one leaves the other way.
                final bool incoming = child.key == now;
                final double from = (_rising == incoming) ? 0.8 : -0.8;
                return SlideTransition(
                  position: Tween<Offset>(
                    begin: Offset(0, from),
                    end: Offset.zero,
                  ).animate(a),
                  child: FadeTransition(opacity: a, child: child),
                );
              },
              child: Text(
                '$_seen',
                key: now,
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
