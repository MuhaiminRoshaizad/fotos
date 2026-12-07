import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preferences.dart';

/// Paths kept in preferences under [key], newest first, that follow their
/// files and folders through renames and moves. A path that has since been
/// deleted is left out by the pages that show it.
abstract class PathListNotifier extends AsyncNotifier<List<String>> {
  String get key;

  @override
  Future<List<String>> build() async =>
      await ref.watch(preferencesProvider).getStringList(key) ??
      const <String>[];

  Future<void> _save(List<String> next) async {
    state = AsyncData<List<String>>(next);
    await ref.read(preferencesProvider).setStringList(key, next);
  }

  Future<void> toggle(String path) {
    final List<String> now = state.value ?? const <String>[];
    return _save(
      now.contains(path)
          ? (List<String>.of(now)..remove(path))
          : <String>[path, ...now],
    );
  }

  /// Keeps the paths of something renamed or moved from [from] to [to]: its
  /// own, and those of anything inside it when it is a folder.
  Future<void> follow(String from, String to) async {
    final List<String> now = state.value ?? const <String>[];
    String moved(String path) => path == from
        ? to
        : path.startsWith('$from/')
        ? '$to${path.substring(from.length)}'
        : path;
    final List<String> next = <String>[for (final String p in now) moved(p)];
    if (!listEquals(next, now)) await _save(next);
  }
}
