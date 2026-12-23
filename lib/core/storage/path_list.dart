import 'package:flutter/foundation.dart' show listEquals, protected;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'path_moves.dart';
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
    changed(next);
  }

  /// Called with the paths after each change, for a list something
  /// outside fotos also has to know.
  @protected
  void changed(List<String> paths) {}

  Future<void> toggle(String path) {
    final List<String> now = state.value ?? const <String>[];
    return _save(
      now.contains(path)
          ? (List<String>.of(now)..remove(path))
          : <String>[path, ...now],
    );
  }

  /// Puts the list back to [before], for Undo.
  Future<void> restore(List<String> before) => _save(before);

  /// Keeps the paths of things renamed or moved ([moves], old path to new):
  /// their own, and those of anything inside a moved folder.
  Future<void> follow(Map<String, String> moves) async {
    final List<String> now = state.value ?? const <String>[];
    final List<String> next = <String>[
      for (final String p in now) movedPath(p, moves),
    ];
    if (!listEquals(next, now)) await _save(next);
  }
}
