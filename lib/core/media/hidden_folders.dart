import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/path_list.dart';

/// Folders whose pictures stay out of the Photos tab, with every folder
/// inside them, by full path. Albums and Files still show them.
class HiddenFoldersNotifier extends PathListNotifier {
  @override
  String get key => 'photos.hiddenFolders';
}

final hiddenFoldersProvider =
    AsyncNotifierProvider<HiddenFoldersNotifier, List<String>>(
      HiddenFoldersNotifier.new,
    );

/// Whether the file at [path] is inside one of [folders].
bool isUnderAny(String path, List<String> folders) =>
    folders.any((String f) => path.startsWith('$f/'));
