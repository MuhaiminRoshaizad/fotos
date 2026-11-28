import 'package:photo_manager/photo_manager.dart';

import '../format/formatters.dart';
import '../format/natural_sort.dart';
import '../widgets/scroll_handle.dart';

enum MediaSortBy {
  taken('Date taken'),
  name('Name'),
  length('Length');

  const MediaSortBy(this.label);
  final String label;

  /// Labels for the two directions, first being the default.
  (String, String) get directions => switch (this) {
    MediaSortBy.taken => ('Newest first', 'Oldest first'),
    MediaSortBy.name => ('A to Z', 'Z to A'),
    MediaSortBy.length => ('Longest first', 'Shortest first'),
  };
}

class MediaSort {
  const MediaSort(
    this.by, {
    this.reversed = false,
    this.favouritesFirst = false,
  });

  final MediaSortBy by;

  /// False means the first of [MediaSortBy.directions].
  final bool reversed;

  /// Favourites come before everything else, each part in this order, the
  /// way a pinned album sits at the top of the Albums tab.
  final bool favouritesFirst;

  static const MediaSort standard = MediaSort(MediaSortBy.taken);

  bool get groupsByDate => by == MediaSortBy.taken;

  String encode() =>
      '${by.name}:${reversed ? 1 : 0}${favouritesFirst ? ':f' : ''}';

  static MediaSort decode(String s) {
    final List<String> p = s.split(':');
    final MediaSortBy by = MediaSortBy.values.firstWhere(
      (MediaSortBy b) => b.name == p.first,
      orElse: () => MediaSortBy.taken,
    );
    return MediaSort(
      by,
      reversed: p.length > 1 && p[1] == '1',
      favouritesFirst: p.length > 2 && p[2] == 'f',
    );
  }

  /// [items] arrive newest first by date taken.
  List<AssetEntity> apply(List<AssetEntity> items) {
    final List<AssetEntity> sorted = _order(items);
    if (!favouritesFirst) return sorted;
    return <AssetEntity>[
      ...sorted.where((AssetEntity e) => e.isFavorite),
      ...sorted.where((AssetEntity e) => !e.isFavorite),
    ];
  }

  List<AssetEntity> _order(List<AssetEntity> items) {
    final List<AssetEntity> out = List<AssetEntity>.of(items);
    switch (by) {
      case MediaSortBy.taken:
        break;
      case MediaSortBy.name:
        out.sort(
          (AssetEntity a, AssetEntity b) =>
              naturalCompare(a.title ?? '', b.title ?? ''),
        );
      case MediaSortBy.length:
        out.sort(
          (AssetEntity a, AssetEntity b) => b.duration.compareTo(a.duration),
        );
    }
    return reversed ? out.reversed.toList() : out;
  }
}

/// What a list's scroll handle says when it is sorted by name (how far
/// in, as a comic's pages are named 001.jpg on) or by length (the video's
/// length, marked in bands). Sorted by date it shows the date instead.
HandleLabel Function(AssetEntity item, int index, int count)? sortHandleLabel(
  MediaSortBy by,
) => switch (by) {
  MediaSortBy.taken => null,
  MediaSortBy.name => (AssetEntity item, int index, int count) => HandleLabel(
    '${index + 1}',
    secondary: 'of $count',
  ),
  MediaSortBy.length =>
    (AssetEntity item, int index, int count) => item.type == AssetType.video
        ? HandleLabel(
            Fmt.duration(Duration(seconds: item.duration)),
            secondary: 'long',
            mark: switch (item.duration) {
              >= 600 => 'Over 10 min',
              >= 60 => '1 to 10 min',
              _ => 'Under 1 min',
            },
          )
        : const HandleLabel('Photo', mark: 'Photos'),
};
