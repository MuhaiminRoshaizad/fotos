import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable, mapEquals;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/path_moves.dart';
import '../storage/preferences.dart';
import 'read_mode.dart';

/// How far a chapter (a folder of pages) has been read.
@immutable
class ChapterProgress {
  const ChapterProgress({
    required this.page,
    required this.total,
    required this.read,
    required this.at,
  });

  /// The last page seen, counted from 0.
  final int page;

  /// The pages in the chapter when it was last read.
  final int total;

  /// Finished: the last page was reached, or it was marked as read. A
  /// finished chapter stays finished when paged back through.
  final bool read;

  /// When it was last read, to find the chapter to continue in a series.
  final DateTime at;

  /// Pages seen out of the total, for the bar on a started chapter.
  double get fraction => total <= 0 ? 0 : ((page + 1) / total).clamp(0, 1);

  Map<String, Object> _encode() => <String, Object>{
    'p': page,
    'n': total,
    'r': read,
    't': at.millisecondsSinceEpoch,
  };

  static ChapterProgress _decode(Map<String, Object?> m) => ChapterProgress(
    page: (m['p']! as num).toInt(),
    total: (m['n']! as num).toInt(),
    read: m['r']! as bool,
    at: DateTime.fromMillisecondsSinceEpoch((m['t']! as num).toInt()),
  );

  @override
  bool operator ==(Object other) =>
      other is ChapterProgress &&
      other.page == page &&
      other.total == total &&
      other.read == read &&
      other.at == at;

  @override
  int get hashCode => Object.hash(page, total, read, at);
}

/// The time progress is stamped with; replaced in tests.
final readingClockProvider = Provider<DateTime Function()>(
  (Ref ref) => DateTime.now,
);

/// The chapter inside [series] read most recently, the one Continue
/// reading opens; null when none of its chapters has been read.
String? lastReadIn(Map<String, ChapterProgress> all, String series) {
  final String prefix = '$series/';
  String? best;
  DateTime? when;
  for (final MapEntry<String, ChapterProgress> e in all.entries) {
    final String k = e.key;
    if (!k.startsWith(prefix) || k.indexOf('/', prefix.length) >= 0) continue;
    if (when == null || e.value.at.isAfter(when)) {
      best = k;
      when = e.value.at;
    }
  }
  return best;
}

/// The series (a readingKey) holding the chapter read last of those two
/// folders down inside [shelf], or null when none of them has been read.
String? lastSeriesIn(Map<String, ChapterProgress> all, String shelf) {
  final String prefix = '$shelf/';
  String? best;
  DateTime? when;
  for (final MapEntry<String, ChapterProgress> e in all.entries) {
    final String k = e.key;
    if (!k.startsWith(prefix)) continue;
    final int cut = k.indexOf('/', prefix.length);
    if (cut < 0) continue;
    if (when == null || e.value.at.isAfter(when)) {
      best = k.substring(0, cut);
      when = e.value.at;
    }
  }
  return best;
}

/// Chapters' reading progress by readingKey (the folder's path inside
/// storage), kept across launches.
class ReadingProgressNotifier
    extends AsyncNotifier<Map<String, ChapterProgress>> {
  static const String _key = 'reading.progress';

  @override
  Future<Map<String, ChapterProgress>> build() async {
    final String? raw = await ref.watch(preferencesProvider).getString(_key);
    if (raw == null) return const <String, ChapterProgress>{};
    return <String, ChapterProgress>{
      for (final MapEntry<String, Object?> e
          in (jsonDecode(raw) as Map<String, Object?>).entries)
        e.key: ChapterProgress._decode(e.value! as Map<String, Object?>),
    };
  }

  Map<String, ChapterProgress> get _now =>
      state.value ?? const <String, ChapterProgress>{};

  /// Waits for the stored progress, so a change made while it still loads
  /// is not overwritten by it.
  Future<void> _loaded() async {
    try {
      await future;
    } on Object {
      // Unreadable progress starts afresh.
    }
  }

  Future<void> _save(Map<String, ChapterProgress> next) async {
    state = AsyncData<Map<String, ChapterProgress>>(next);
    await ref
        .read(preferencesProvider)
        .setString(
          _key,
          jsonEncode(<String, Object>{
            for (final MapEntry<String, ChapterProgress> e in next.entries)
              e.key: e.value._encode(),
          }),
        );
  }

  /// [page] (from 0) of [total] in [folder] is on show. The last page
  /// finishes the chapter.
  Future<void> seen(String folder, int page, int total) async {
    await _loaded();
    final ChapterProgress? was = _now[folder];
    if (was != null && was.page == page && was.total == total) return;
    await _save(<String, ChapterProgress>{
      ..._now,
      folder: ChapterProgress(
        page: page,
        total: total,
        read: (was?.read ?? false) || page >= total - 1,
        at: ref.read(readingClockProvider)(),
      ),
    });
  }

  /// Marks [folders] finished; their last page seen stays as it was.
  /// Marking is not reading, so a chapter never opened gets no time and
  /// Continue reading stays on the chapter actually read last.
  Future<void> markRead(Iterable<String> folders) async {
    await _loaded();
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(0);
    await _save(<String, ChapterProgress>{
      ..._now,
      for (final String f in folders)
        f: ChapterProgress(
          page: _now[f]?.page ?? 0,
          total: _now[f]?.total ?? 0,
          read: true,
          at: _now[f]?.at ?? at,
        ),
    });
  }

  /// Forgets [folders]' progress, so they read as never opened.
  Future<void> markUnread(Iterable<String> folders) async {
    await _loaded();
    final Set<String> gone = folders.toSet();
    await _save(<String, ChapterProgress>{
      for (final MapEntry<String, ChapterProgress> e in _now.entries)
        if (!gone.contains(e.key)) e.key: e.value,
    });
  }

  /// Puts back progress as it was in [before], taken with [progressOf]:
  /// each folder's own, and none for a folder that had none. For Undo.
  Future<void> restore(Map<String, ChapterProgress?> before) async {
    await _loaded();
    final Map<String, ChapterProgress> next = <String, ChapterProgress>{
      ..._now,
    };
    before.forEach((String folder, ChapterProgress? was) {
      if (was == null) {
        next.remove(folder);
      } else {
        next[folder] = was;
      }
    });
    await _save(next);
  }

  /// Keeps progress on folders renamed or moved ([moves], old readingKey
  /// to new), and on the folders inside them.
  Future<void> follow(Map<String, String> moves) async {
    await _loaded();
    final Map<String, ChapterProgress> next = <String, ChapterProgress>{
      for (final MapEntry<String, ChapterProgress> e in _now.entries)
        movedPath(e.key, moves): e.value,
    };
    if (!mapEquals(next, _now)) await _save(next);
  }
}

/// [folders]' progress in [all] as it stands, null where there is none, to
/// hand to [ReadingProgressNotifier.restore] for Undo.
Map<String, ChapterProgress?> progressOf(
  Map<String, ChapterProgress> all,
  Iterable<String> folders,
) => <String, ChapterProgress?>{for (final String f in folders) f: all[f]};

/// Keeps [page] (from 0) of [total] as the place reached in [folder], when
/// the folder is read as a comic: on a shelf in [shelves], or in Pages or
/// Strip. A folder looked through as photos, such as the camera's, keeps no
/// progress and never shows as read. Called from a viewer's build, so it
/// waits for the frame to end.
void notePage(
  WidgetRef ref,
  String? folder,
  int page,
  int total, {
  Iterable<String> shelves = const <String>[],
}) {
  if (folder == null || page < 0 || total <= 0) return;
  if (!readAsComic(
    ref.read(readModesProvider).value,
    folder,
    shelves: shelves,
  )) {
    return;
  }
  final ReadingProgressNotifier progress = ref.read(
    readingProgressProvider.notifier,
  );
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => progress.seen(folder, page, total),
  );
}

final readingProgressProvider =
    AsyncNotifierProvider<
      ReadingProgressNotifier,
      Map<String, ChapterProgress>
    >(ReadingProgressNotifier.new);
