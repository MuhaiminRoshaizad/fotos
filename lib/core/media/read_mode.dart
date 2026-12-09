import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../storage/path_moves.dart';
import '../storage/preferences.dart';

/// How a folder's pictures are read, switched from the viewer's top bar.
enum ReadMode {
  /// Swipe sideways; a tap shows or hides the controls.
  photos('Photos'),

  /// As photos, but a tap on the left or right third turns the page, for
  /// comics; the middle third shows or hides the controls.
  pages('Pages'),

  /// Every page joined top to bottom in one long scroll.
  strip('Strip');

  const ReadMode(this.label);
  final String label;

  static ReadMode decode(String s) => ReadMode.values.firstWhere(
    (ReadMode m) => m.name == s,
    orElse: () => ReadMode.photos,
  );
}

/// A folder's key for its reading mode: its path inside shared storage with
/// no slash at either end ("Comic/Album/Iron Orchard"). The same folder
/// gets the same key whether it is opened as an album or from Files.
String readingKey(String relativePath) =>
    relativePath.replaceAll(RegExp(r'^/+|/+$'), '');

/// The [readingKey] of the folder at [path] in storage under [root], its
/// parts joined with / on any platform, as Albums writes them.
String readingKeyAt(String path, String root) =>
    readingKey(p.split(p.relative(path, from: root)).join('/'));

/// The key holding the mode last chosen for a folder inside [parent]: the
/// parent's key with a slash after it, which no folder's own key can be.
String _besideKey(String folder) {
  final int slash = folder.lastIndexOf('/');
  return '${slash < 0 ? '' : folder.substring(0, slash)}/';
}

/// The followed folder in [shelves] (galleries following a folder, as
/// readingKeys) that [folder] sits inside, the nearest if several; null
/// when it is on none. A shelf's own folder is not on it.
String? shelfOf(Iterable<String> shelves, String? folder) {
  if (folder == null) return null;
  String? best;
  for (final String s in shelves) {
    if (folder.startsWith('$s/') && s.length > (best?.length ?? -1)) best = s;
  }
  return best;
}

/// The key holding the mode last chosen anywhere on [shelf]. Two slashes
/// end it, which neither a folder's key nor a parent's key has.
String _shelfKey(String shelf) => '$shelf//';

/// The mode [folder] is read in: its own if it has one, else the one last
/// chosen for a folder beside it (the next comic in Comic/Album opens as
/// the last one was read), else, on a shelf in [shelves], the one last
/// chosen anywhere on that shelf (a new series reads like the others),
/// else Photos. Photos too for a mixed view such as the Photos tab, which
/// has no folder.
ReadMode readModeFor(
  Map<String, ReadMode>? modes,
  String? folder, {
  Iterable<String> shelves = const <String>[],
}) {
  if (folder == null || modes == null) return ReadMode.photos;
  final String? shelf = shelfOf(shelves, folder);
  return modes[folder] ??
      modes[_besideKey(folder)] ??
      (shelf == null ? null : modes[_shelfKey(shelf)]) ??
      ReadMode.photos;
}

/// Whether [folder] is read as a comic: on a shelf in [shelves] in any
/// mode, elsewhere only in Pages or Strip. Only then does it keep reading
/// progress and offer Mark as read.
bool readAsComic(
  Map<String, ReadMode>? modes,
  String? folder, {
  Iterable<String> shelves = const <String>[],
}) =>
    folder != null &&
    (shelfOf(shelves, folder) != null ||
        readModeFor(modes, folder) != ReadMode.photos);

/// Folders' reading modes by [readingKey], and for each parent the mode
/// last chosen inside it.
class ReadModesNotifier extends AsyncNotifier<Map<String, ReadMode>> {
  static const String _key = 'reading.folders';

  @override
  Future<Map<String, ReadMode>> build() async {
    final String? raw = await ref.watch(preferencesProvider).getString(_key);
    if (raw == null) return const <String, ReadMode>{};
    return <String, ReadMode>{
      for (final MapEntry<String, Object?> e
          in (jsonDecode(raw) as Map<String, Object?>).entries)
        e.key: ReadMode.decode(e.value! as String),
    };
  }

  Future<void> _save(Map<String, ReadMode> next) async {
    state = AsyncData<Map<String, ReadMode>>(next);
    await ref
        .read(preferencesProvider)
        .setString(
          _key,
          jsonEncode(<String, String>{
            for (final MapEntry<String, ReadMode> e in next.entries)
              e.key: e.value.name,
          }),
        );
  }

  /// Sets [folder]'s mode, and makes it the one the folders beside it start
  /// in, and on a shelf in [shelves] the one its new series start in. The
  /// folder keeps it even as Photos, so a later choice beside it doesn't
  /// change a folder already set.
  Future<void> set(
    String folder,
    ReadMode mode, {
    Iterable<String> shelves = const <String>[],
  }) {
    final String beside = _besideKey(folder);
    final String? shelf = shelfOf(shelves, folder);
    return _save(<String, ReadMode>{
      for (final MapEntry<String, ReadMode> e
          in (state.value ?? const <String, ReadMode>{}).entries)
        if (e.key != folder && e.key != beside) e.key: e.value,
      folder: mode,
      if (mode != ReadMode.photos) beside: mode,
      if (shelf != null) _shelfKey(shelf): mode,
    });
  }

  /// Keeps modes on folders renamed or moved ([moves], old [readingKey] to
  /// new), and on the folders inside them.
  Future<void> follow(Map<String, String> moves) async {
    final Map<String, ReadMode> now = state.value ?? const <String, ReadMode>{};
    final Map<String, ReadMode> next = <String, ReadMode>{
      for (final MapEntry<String, ReadMode> e in now.entries)
        movedPath(e.key, moves): e.value,
    };
    if (!mapEquals(next, now)) await _save(next);
  }
}

final readModesProvider =
    AsyncNotifierProvider<ReadModesNotifier, Map<String, ReadMode>>(
      ReadModesNotifier.new,
    );
