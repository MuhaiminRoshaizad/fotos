import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/native_channel.dart';
import '../storage/path_list.dart';

/// Folders whose pictures stay out of the Photos tab and the home screen
/// widget, with every folder inside them, by full path. Albums and Files
/// still show them.
class HiddenFoldersNotifier extends PathListNotifier {
  @override
  String get key => 'photos.hiddenFolders';

  @override
  Future<List<String>> build() async {
    final List<String> paths = await super.build();
    // Widgets set up before the list last changed learn it on launch.
    changed(paths);
    return paths;
  }

  @override
  void changed(List<String> paths) {
    ref
        .read(nativeChannelProvider)
        .setWidgetHiddenFolders(paths)
        .catchError((Object _) {});
  }
}

final hiddenFoldersProvider =
    AsyncNotifierProvider<HiddenFoldersNotifier, List<String>>(
      HiddenFoldersNotifier.new,
    );

/// Whether the file at [path] is inside one of [folders].
bool isUnderAny(String path, List<String> folders) =>
    folders.any((String f) => path.startsWith('$f/'));
