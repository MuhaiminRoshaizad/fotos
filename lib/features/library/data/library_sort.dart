import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/media_sort.dart';
import '../../../core/storage/preferences.dart';

/// The orders a tab's Sort sheet offers. Photos have no length to sort by.
List<MediaSortBy> sortChoicesFor(MediaKind kind) => <MediaSortBy>[
  for (final MediaSortBy b in MediaSortBy.values)
    if (kind != MediaKind.photos || b != MediaSortBy.length) b,
];

/// The Photos and Videos tabs' orders, each kept apart and across launches.
class LibrarySortNotifier extends AsyncNotifier<Map<MediaKind, MediaSort>> {
  static const List<MediaKind> _tabs = <MediaKind>[
    MediaKind.photos,
    MediaKind.videos,
  ];

  static String _key(MediaKind kind) => 'library.sort.${kind.name}';

  @override
  Future<Map<MediaKind, MediaSort>> build() async {
    final SharedPreferencesAsync prefs = ref.watch(preferencesProvider);
    final Map<MediaKind, MediaSort> out = <MediaKind, MediaSort>{};
    for (final MediaKind k in _tabs) {
      final String? saved = await prefs.getString(_key(k));
      out[k] = saved == null ? MediaSort.standard : MediaSort.decode(saved);
    }
    return out;
  }

  Future<void> set(MediaKind kind, MediaSort sort) async {
    state = AsyncData<Map<MediaKind, MediaSort>>(<MediaKind, MediaSort>{
      ...?state.value,
      kind: sort,
    });
    await ref.read(preferencesProvider).setString(_key(kind), sort.encode());
  }
}

final librarySortProvider =
    AsyncNotifierProvider<LibrarySortNotifier, Map<MediaKind, MediaSort>>(
      LibrarySortNotifier.new,
    );

/// A tab's items in its order. Sorted here rather than in the screen, as
/// an album's are, so a new order replaces the grid without the skeleton.
final sortedLibraryProvider =
    FutureProvider.family<List<AssetEntity>, MediaKind>((
      Ref ref,
      MediaKind kind,
    ) async {
      final MediaSort sort =
          (await ref.watch(librarySortProvider.future))[kind] ??
          MediaSort.standard;
      final List<AssetEntity> items = await ref.watch(
        libraryProvider(kind).future,
      );
      return sort.apply(
        items,
        sizes: sort.by == MediaSortBy.size
            ? await ref.watch(mediaSizesProvider.future)
            : const <String, int>{},
      );
    });
