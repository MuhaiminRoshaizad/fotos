import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/format/formatters.dart';
import '../../../core/format/natural_sort.dart';
import '../../../core/haptics/app_haptics.dart';
import '../../../core/media/album_id.dart';
import '../../../core/media/hidden_folders.dart';
import '../../../core/media/media_providers.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/batch_progress.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/sort_sheet.dart';
import '../../../core/widgets/toast.dart';
import '../../albums/data/album_prefs.dart';
import '../../albums/data/galleries.dart';
import '../../albums/presentation/album_tiles.dart' show galleryLocation;
import '../../albums/presentation/albums_providers.dart';
import '../../albums/presentation/follow_albums.dart';
import '../domain/file_entry.dart';
import '../data/files_repository.dart';
import 'file_media_viewer.dart';
import 'files_providers.dart';
import 'folder_picker.dart';

/// Opens [entry] the way its type calls for. [siblings] are the folder's
/// entries, so photos and videos can be paged through; [onShow] is told
/// each one the viewer comes to.
Future<void> openEntry(
  BuildContext context,
  WidgetRef ref,
  FileEntry entry,
  List<FileEntry> siblings, {
  ValueChanged<FileEntry>? onShow,
}) async {
  switch (entry.kind) {
    case FileKind.folder:
      context.push(
        Uri(
          path: '/files/folder',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case FileKind.image:
    case FileKind.video:
      final List<FileEntry> media = siblings
          .where((FileEntry e) => e.isMedia)
          .toList();
      openFileMedia(context, media, media.indexOf(entry), onShow: onShow);
    case FileKind.pdf:
      context.push(
        Uri(
          path: '/files/pdf',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case FileKind.text:
      context.push(
        Uri(
          path: '/files/text',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case FileKind.zip:
      await showEntryActions(context, ref, entry);
    case FileKind.other:
      final bool opened = await ref
          .read(nativeChannelProvider)
          .openWith(entry.path);
      if (!opened && context.mounted) {
        showToast(
          context,
          'No app on this phone can open ${entry.name}.',
          failed: true,
        );
      }
  }
}

void _refresh(WidgetRef ref) {
  ref.invalidate(folderProvider);
  ref.invalidate(storageStatsProvider);
  ref.invalidate(libraryProvider);
  ref.invalidate(albumsProvider);
}

/// The More sheet for a file or folder.
Future<void> showEntryActions(
  BuildContext context,
  WidgetRef ref,
  FileEntry entry,
) async {
  final NativeChannel native = ref.read(nativeChannelProvider);
  ZipInfo? zip;
  if (entry.kind == FileKind.zip) {
    try {
      zip = await native.zipInfo(entry.path);
    } on Exception {
      zip = null;
    }
    if (!context.mounted) return;
  }
  final bool onTop = (ref.read(topPinsProvider).value ?? const <String>[])
      .contains(entry.path);
  final bool onTab = (ref.read(filesTabPinsProvider).value ?? const <String>[])
      .contains(entry.path);
  final bool hidden = (await ref.read(
    hiddenFoldersProvider.future,
  )).contains(entry.path);
  final String? root = ref.read(storageRootProvider).value;
  final String? key = root == null || !entry.isFolder
      ? null
      : readingKey(p.split(p.relative(entry.path, from: root)).join('/'));
  Gallery? following;
  for (final Gallery g in await ref.read(galleriesProvider.future)) {
    if (key != null && g.folder == key) following = g;
  }
  final String? usual = zip != null && !zip.takeout
      ? await _usualTarget(ref, p.dirname(entry.path))
      : null;
  if (!context.mounted) return;
  // On the Files tab itself a folder has one Pin, to its Pinned section;
  // keeping it first in a list it already heads would mean nothing.
  final bool onFilesTab =
      p.dirname(entry.path) == ref.read(storageRootProvider).value;
  final String? choice = await showActionSheet<String>(
    context,
    title: entry.name,
    message: entry.kind == FileKind.zip
        ? (zip == null
              ? "This ZIP can't be read. It may be damaged."
              : '${Fmt.size(entry.size)} · ${Fmt.count(zip.files, 'file')} inside')
        : entry.isFolder
        ? Fmt.date(entry.modified)
        : '${Fmt.size(entry.size)} · ${Fmt.date(entry.modified)}',
    choices: <SheetChoice<String>>[
      if (zip != null && zip.takeout)
        const SheetChoice<String>('takeout', 'Import from Google Takeout'),
      if (zip != null && !zip.takeout) ...const <SheetChoice<String>>[
        SheetChoice<String>('viewContents', 'View contents'),
      ],
      if (usual != null) SheetChoice<String>('usual', _usualLabel(usual)),
      if (zip != null && !zip.takeout) ...const <SheetChoice<String>>[
        SheetChoice<String>('extractHere', 'Extract here'),
        SheetChoice<String>('extractTo', 'Extract to…'),
      ],
      if (!entry.isFolder) ...const <SheetChoice<String>>[
        SheetChoice<String>('openWith', 'Open with another app'),
        SheetChoice<String>('share', 'Share'),
      ],
      if (onFilesTab && entry.isFolder)
        SheetChoice<String>('tab', onTab ? 'Unpin' : 'Pin')
      else ...<SheetChoice<String>>[
        SheetChoice<String>('top', onTop ? 'Unpin from top' : 'Pin to top'),
        if (entry.isFolder)
          SheetChoice<String>(
            'tab',
            onTab ? 'Remove from Files tab' : 'Add to Files tab',
          ),
      ],
      if (key != null)
        SheetChoice<String>(
          'gallery',
          following == null ? 'Make a gallery' : 'Open gallery',
        ),
      if (entry.isFolder)
        SheetChoice<String>(
          'hide',
          hidden ? 'Show in Photos' : 'Hide from Photos',
        ),
      const SheetChoice<String>('rename', 'Rename'),
      const SheetChoice<String>('move', 'Move to…'),
      const SheetChoice<String>('copy', 'Copy to…'),
      const SheetChoice<String>('delete', 'Delete', destructive: true),
    ],
  );
  if (choice == null || !context.mounted) return;
  // The folder list can be rebuilt while an action runs (it is after any
  // change to the folder), taking this row with it; the toast must not go
  // with it.
  final OverlayState overlay = Overlay.of(context, rootOverlay: true);
  void say(
    String message, {
    bool failed = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) => showToast(
    context,
    message,
    failed: failed,
    actionLabel: actionLabel,
    onAction: onAction,
    overlay: overlay,
  );
  switch (choice) {
    case 'takeout':
      context.push(
        Uri(
          path: '/takeout/import',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case 'viewContents':
      context.push(
        Uri(
          path: '/files/zip',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case 'usual':
      await _extract(context, ref, entry, usual!);
    case 'extractHere':
      await _extract(context, ref, entry, p.dirname(entry.path));
    case 'extractTo':
      final String root = await ref.read(storageRootProvider.future);
      if (!context.mounted) return;
      final String? dir = await pickFolder(
        context,
        ref,
        start: p.dirname(entry.path),
        root: root,
        action: 'Extract here',
      );
      if (dir != null && context.mounted) {
        await ref
            .read(extractTargetsProvider.notifier)
            .remember(p.dirname(entry.path), dir);
        if (!context.mounted) return;
        await _extract(context, ref, entry, dir);
      }
    case 'openWith':
      final bool ok = await native.openWith(entry.path);
      if (!ok && context.mounted) {
        showToast(
          context,
          'No app on this phone can open ${entry.name}.',
          failed: true,
        );
      }
    case 'share':
      await shareEntries(context, <FileEntry>[entry]);
    case 'top':
      await ref.read(topPinsProvider.notifier).toggle(entry.path);
      say(onTop ? 'Unpinned ${entry.name}' : 'Pinned ${entry.name} to the top');
    case 'gallery':
      if (following != null) {
        unawaited(context.push(galleryLocation(following.id)));
        return;
      }
      final GoRouter? router = GoRouter.maybeOf(context);
      final List<Gallery> before = await ref.read(galleriesProvider.future);
      if (!context.mounted) return;
      String? id;
      await runBatch<FileEntry>(
        context,
        verb: 'Setting up',
        doneVerb: 'Set up',
        what: 'the gallery',
        items: <FileEntry>[entry],
        // Quick unless the albums are still being read.
        show: ref.read(albumsProvider).isLoading,
        each: (_) async => id = await ref
            .read(galleriesProvider.notifier)
            .follow(entry.name, key!),
      );
      final String? made = id;
      if (made == null) {
        say('Couldn\'t make the gallery ${entry.name}.', failed: true);
        return;
      }
      final Gallery? taken = before
          .where((Gallery g) => g.id == made)
          .firstOrNull;
      say(
        taken == null
            ? 'Made the gallery ${entry.name}'
            : '${taken.name} now follows ${entry.name}',
        actionLabel: 'Open',
        onAction: () => router?.push(galleryLocation(made)),
      );
    case 'hide':
      await ref.read(hiddenFoldersProvider.notifier).toggle(entry.path);
      say(
        hidden
            ? '${entry.name} is back in Photos'
            : '${entry.name} is hidden from Photos',
      );
    case 'tab':
      await ref.read(filesTabPinsProvider.notifier).toggle(entry.path);
      say(
        onTab
            ? (onFilesTab
                  ? 'Unpinned ${entry.name}'
                  : 'Removed ${entry.name} from the Files tab')
            : (onFilesTab
                  ? 'Pinned ${entry.name}'
                  : 'Added ${entry.name} to the Files tab'),
      );
    case 'rename':
      await _rename(context, ref, entry);
    case 'move':
    case 'copy':
      await transferEntries(context, ref, <FileEntry>[
        entry,
      ], move: choice == 'move');
    case 'delete':
      await deleteEntry(context, ref, entry);
  }
}

/// Pins and a folder's own sort stay with what was renamed or moved, and
/// so do the albums of that folder and every folder inside it.
///
/// It takes [providers] rather than a ref: the row that started it can be
/// gone by the time it runs.
Future<void> followRenamed(
  ProviderContainer providers,
  String from,
  String to,
) async {
  await providers.read(topPinsProvider.notifier).follow(from, to);
  await providers.read(filesTabPinsProvider.notifier).follow(from, to);
  await providers.read(fileSortsProvider.notifier).follow(from, to);
  await providers.read(hiddenFoldersProvider.notifier).follow(from, to);
  await providers.read(extractTargetsProvider.notifier).follow(from, to);
  await followAlbums(providers, await _albumsMoved(from, to));
  final String? root = providers.read(storageRootProvider).value;
  if (root != null) {
    await providers
        .read(readModesProvider.notifier)
        .follow(
          readingKey(p.split(p.relative(from, from: root)).join('/')),
          readingKey(p.split(p.relative(to, from: root)).join('/')),
        );
    await providers
        .read(galleriesProvider.notifier)
        .followFolder(
          readingKey(p.split(p.relative(from, from: root)).join('/')),
          readingKey(p.split(p.relative(to, from: root)).join('/')),
        );
  }
}

/// Old album id to new for a folder now at [to], once at [from], and every
/// folder inside it; nothing for a file.
Future<Map<String, String>> _albumsMoved(String from, String to) async {
  if (!await FileSystemEntity.isDirectory(to)) return <String, String>{};
  final Map<String, String> moved = <String, String>{
    albumIdOf(from): albumIdOf(to),
  };
  try {
    await for (final FileSystemEntity e in Directory(
      to,
    ).list(recursive: true, followLinks: false)) {
      if (e is Directory) {
        moved[albumIdOf(from + e.path.substring(to.length))] = albumIdOf(
          e.path,
        );
      }
    }
  } on FileSystemException {
    // A folder that can't be read keeps what was gathered before it.
  }
  return moved;
}

/// Asks for a name and makes a folder of it in [dir].
Future<void> createFolderIn(
  BuildContext context,
  WidgetRef ref,
  String dir,
) async {
  final List<FileEntry> here =
      ref.read(folderProvider(dir)).value ?? const <FileEntry>[];
  final String? name = await promptName(
    context,
    title: 'New folder',
    label: 'Folder name',
    hint: 'e.g. Receipts',
    confirmLabel: 'Create',
    validate: (String v) =>
        validateFolderName(v, here.map((FileEntry e) => e.name)),
  );
  if (name == null) return;
  await ref.read(filesRepositoryProvider).createFolder(dir, name);
  ref.invalidate(folderProvider(dir));
  if (context.mounted) showToast(context, 'Created $name');
}

/// The ⋯ menu of a folder's bar: New folder, grid or list, and Sort, so
/// the bar keeps only Select beside it.
Future<void> showFolderMenu(
  BuildContext context,
  WidgetRef ref,
  String dir,
) async {
  final bool grid = ref.read(filesGridProvider).value ?? false;
  final bool empty =
      (ref.read(folderProvider(dir)).value ?? const <FileEntry>[]).isEmpty;
  final String? choice = await showActionSheet<String>(
    context,
    // The Files tab is storage's top folder, named "0" by Android; call it
    // what the tab is called.
    title: dir == ref.read(storageRootProvider).value
        ? 'Files'
        : p.basename(dir),
    choices: <SheetChoice<String>>[
      const SheetChoice<String>('new', 'New folder'),
      SheetChoice<String>('view', grid ? 'Show as list' : 'Show as grid'),
      if (!empty) const SheetChoice<String>('sort', 'Sort…'),
    ],
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'new':
      await createFolderIn(context, ref, dir);
    case 'view':
      await ref.read(filesGridProvider.notifier).toggle();
    case 'sort':
      await showFolderSortSheet(context, ref, dir);
  }
}

/// Chooses how the folder at [dir] is sorted, or the default for all.
Future<void> showFolderSortSheet(
  BuildContext context,
  WidgetRef ref,
  String dir,
) async {
  final FileSort current =
      (ref.read(fileSortsProvider).value ?? const FileSorts()).sortFor(dir);
  final SortPick? next = await pickSort(
    context,
    title: 'Sort',
    labels: <String>[for (final FileSortBy b in FileSortBy.values) b.label],
    directions: <(String, String)>[
      for (final FileSortBy b in FileSortBy.values) b.directions,
    ],
    by: current.by.index,
    reversed: current.reversed,
    forAllLabel: 'Use for all folders',
  );
  if (next == null) return;
  await ref
      .read(fileSortsProvider.notifier)
      .set(
        dir,
        FileSort(FileSortBy.values[next.by], reversed: next.reversed),
        forAll: next.forAll,
      );
}

Future<void> _rename(
  BuildContext context,
  WidgetRef ref,
  FileEntry entry,
) async {
  final Set<String> taken = await ref
      .read(filesRepositoryProvider)
      .namesIn(p.dirname(entry.path));
  if (!context.mounted) return;
  final String? name = await promptName(
    context,
    title: entry.isFolder ? 'Rename folder' : 'Rename file',
    label: 'Name',
    hint: entry.isFolder ? 'e.g. Receipts' : 'e.g. Offer letter.pdf',
    confirmLabel: 'Rename',
    initial: entry.name,
    selectStem: !entry.isFolder,
    validate: (String v) => validateFolderName(v, taken, current: entry.name),
  );
  if (name == null || name == entry.name || !context.mounted) return;
  final ProviderContainer providers = ProviderScope.containerOf(
    context,
    listen: false,
  );
  try {
    final String to = await ref
        .read(filesRepositoryProvider)
        .rename(entry, name);
    await followRenamed(providers, entry.path, to);
    _refresh(ref);
    if (context.mounted) showToast(context, 'Renamed to $name');
  } on FileSystemException {
    AppHaptics.error();
    if (context.mounted) {
      showToast(context, 'Couldn\'t rename ${entry.name}.', failed: true);
    }
  }
}

/// "report.pdf" for one entry, "5 items" for several.
String describeEntries(List<FileEntry> entries) => entries.length == 1
    ? entries.single.name
    : Fmt.count(entries.length, 'item');

/// Shares files through Android's sheet. Folders can't be shared; returns
/// false, having said so, when one is among [entries].
Future<bool> shareEntries(BuildContext context, List<FileEntry> entries) async {
  if (entries.isEmpty) return false;
  if (entries.any((FileEntry e) => e.isFolder)) {
    showToast(
      context,
      'Folders can\'t be shared. Deselect them first.',
      failed: true,
    );
    return false;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[for (final FileEntry e in entries) XFile(e.path)],
    ),
  );
  return true;
}

/// Asks for a folder once, then moves or copies every entry into it.
/// Returns whether anything was attempted.
Future<bool> transferEntries(
  BuildContext context,
  WidgetRef ref,
  List<FileEntry> entries, {
  required bool move,
}) async {
  if (entries.isEmpty) return false;
  final String from = p.dirname(entries.first.path);
  final String root = await ref.read(storageRootProvider.future);
  if (!context.mounted) return false;
  final String? dir = await pickFolder(
    context,
    ref,
    start: from,
    root: root,
    action: move ? 'Move here' : 'Copy here',
    exclude: <String>{
      for (final FileEntry e in entries)
        if (e.isFolder) e.path,
    },
  );
  if (dir == null || !context.mounted) return false;
  if (move && dir == from) return false;
  final repo = ref.read(filesRepositoryProvider);
  final ProviderContainer providers = ProviderScope.containerOf(
    context,
    listen: false,
  );
  final Set<String> taken = await repo.namesIn(dir);
  if (!context.mounted) return false;
  // One file moves at once; a copy of any size is worth showing.
  final bool shown = entries.length > 1 || !move;
  final int failed = await runBatch<FileEntry>(
    context,
    verb: move ? 'Moving' : 'Copying',
    doneVerb: move ? 'Moved' : 'Copied',
    what: describeEntries(entries),
    items: entries,
    nameOf: (FileEntry e) => e.name,
    show: shown,
    each: (FileEntry e) async {
      if (!move) {
        await repo.copyTo(e, dir, taken: taken);
        return;
      }
      final String to = await repo.moveTo(e, dir, taken: taken);
      await followRenamed(providers, e.path, to);
    },
  );
  _refresh(ref);
  // The dialog gives its own tick and buzz when it is shown.
  if (!shown) failed == 0 ? AppHaptics.success() : AppHaptics.error();
  if (context.mounted) {
    final String what = describeEntries(entries);
    showToast(
      context,
      failed == 0
          ? '${move ? 'Moved' : 'Copied'} $what to ${p.basename(dir)}'
          : entries.length == 1
          ? 'Couldn\'t ${move ? 'move' : 'copy'} $what.'
          : 'Couldn\'t ${move ? 'move' : 'copy'} $failed of $what.',
      failed: failed > 0,
    );
  }
  return true;
}

/// Asks, then deletes [entry] for good (files have no system trash).
Future<void> deleteEntry(
  BuildContext context,
  WidgetRef ref,
  FileEntry entry,
) => deleteEntries(context, ref, <FileEntry>[entry]);

/// Asks once, then deletes every entry for good. Returns whether the user
/// confirmed.
Future<bool> deleteEntries(
  BuildContext context,
  WidgetRef ref,
  List<FileEntry> entries,
) async {
  if (entries.isEmpty) return false;
  final bool one = entries.length == 1;
  final bool folders = entries.any((FileEntry e) => e.isFolder);
  final String what = describeEntries(entries);
  final bool ok = await confirmAction(
    context,
    title: 'Delete $what?',
    message: one
        ? (folders
              ? 'The folder and everything in it are deleted for good. They don\'t go to Recently deleted.'
              : 'This file is deleted for good. It doesn\'t go to Recently deleted.')
        : (folders
              ? 'These items, and everything inside the folders, are deleted for good. They don\'t go to Recently deleted.'
              : 'These files are deleted for good. They don\'t go to Recently deleted.'),
    confirmLabel: 'Delete',
  );
  if (!ok || !context.mounted) return false;
  final repo = ref.read(filesRepositoryProvider);
  final int failed = await runBatch<FileEntry>(
    context,
    verb: 'Deleting',
    doneVerb: 'Deleted',
    what: describeEntries(entries),
    items: entries,
    nameOf: (FileEntry e) => e.name,
    show: entries.length > 1,
    each: repo.delete,
  );
  _refresh(ref);
  if (failed > 0 && entries.length == 1) AppHaptics.error();
  if (context.mounted) {
    showToast(
      context,
      failed == 0
          ? 'Deleted $what'
          : one
          ? 'Couldn\'t delete $what.'
          : 'Couldn\'t delete $failed of $what.',
      failed: failed > 0,
    );
  }
  return true;
}

/// Extracts into a new folder named after the ZIP, inside [parent]. Photos
/// and videos inside are scanned, so the folder shows up in Albums.
/// Where a ZIP from [from] usually goes: the folder the last one from there
/// was extracted to, or else the folder of a followed gallery with the same
/// name (comics/source/Haikyuu to comics/album/Haikyuu). Null when neither
/// is there any more or the only one is [from] itself.
Future<String?> _usualTarget(WidgetRef ref, String from) async {
  final String? kept = (await ref.read(extractTargetsProvider.future))[from];
  final List<String> named = <String>[
    for (final Gallery g in await ref.read(galleriesProvider.future))
      if (g.folder != null && p.basename(g.folder!) == p.basename(from))
        g.folder!,
  ];
  final String? root = named.isEmpty
      ? null
      : await ref.read(storageRootProvider.future);
  final List<String> candidates = <String>[
    ?kept,
    for (final String f in named) p.joinAll(<String>[root!, ...f.split('/')]),
  ];
  for (final String dir in candidates) {
    if (dir != from && await Directory(dir).exists()) return dir;
  }
  return null;
}

/// "Extract to Haikyuu".
String _usualLabel(String dir) => 'Extract to ${p.basename(dir)}';

Future<void> _extract(
  BuildContext context,
  WidgetRef ref,
  FileEntry zip,
  String parent,
) async {
  final repo = ref.read(filesRepositoryProvider);
  final NativeChannel native = ref.read(nativeChannelProvider);
  String target = p.join(parent, p.basenameWithoutExtension(zip.name));
  int written = 0;
  Exception? error;
  await runBatch<FileEntry>(
    context,
    verb: 'Extracting',
    doneVerb: 'Extracted',
    what: zip.name,
    items: <FileEntry>[zip],
    progress: native.extractProgress,
    each: (FileEntry z) async {
      try {
        (target, written) = await _extractInto(native, repo, z, parent);
      } on Exception catch (e) {
        error = e;
        rethrow;
      }
    },
  );
  final String message = switch (error) {
    null =>
      'Extracted ${Fmt.count(written, 'file')} into ${p.basename(target)}',
    NotEnoughSpaceException(:final int needed) =>
      'Not enough space. Extracting needs ${Fmt.size(needed)} free.',
    _ => 'Couldn\'t extract ${zip.name}. It may be damaged.',
  };
  _refresh(ref);
  if (context.mounted) {
    showToast(
      context,
      message,
      failed: error != null,
      actionLabel: written > 0 ? 'Open' : null,
      onAction: written > 0
          ? () => context.push(
              Uri(
                path: '/files/folder',
                queryParameters: <String, String>{'path': target},
              ).toString(),
            )
          : null,
    );
  }
  // Best-effort, after the toast so feedback is immediate: point the new
  // album's cover at the comic's first page.
  if (written > 0) await _coverExtractedComic(ref, target);
}

/// Extracts [zip] into a new folder inside [parent], named after the ZIP
/// (numbered if taken), and returns that folder and how many files went
/// in. A ZIP that holds one folder around everything, as a comic zipped as
/// its folder does, has that folder dropped rather than nested.
Future<(String, int)> _extractInto(
  NativeChannel native,
  FilesRepository repo,
  FileEntry zip,
  String parent,
) async {
  final String folder = uniqueName(
    p.basenameWithoutExtension(zip.name),
    await repo.namesIn(parent),
  );
  final String target = p.join(parent, folder);
  final String? top = sharedTopFolder(<String>[
    for (final ZipEntry e in await native.zipEntries(zip.path)) e.name,
  ]);
  return (target, await native.extract(zip.path, target, strip: top ?? ''));
}

/// Extracts every ZIP in [zips], each into its own folder named after it,
/// either beside the ZIPs or in a folder the user picks, behind one dialog
/// counting the ZIPs. Returns whether it ran (false when dismissed).
Future<bool> extractEntries(
  BuildContext context,
  WidgetRef ref,
  List<FileEntry> zips,
) async {
  if (zips.isEmpty) return false;
  final String from = p.dirname(zips.first.path);
  final String? usual = await _usualTarget(ref, from);
  if (!context.mounted) return false;
  final String? choice = await showActionSheet<String>(
    context,
    title: zips.length == 1
        ? 'Extract ${zips.single.name}'
        : 'Extract ${Fmt.count(zips.length, 'ZIP')}',
    message: 'Each ZIP goes into a folder of its own name.',
    choices: <SheetChoice<String>>[
      if (usual != null) SheetChoice<String>('usual', _usualLabel(usual)),
      const SheetChoice<String>('here', 'Extract here'),
      const SheetChoice<String>('to', 'Extract to…'),
    ],
  );
  if (choice == null || !context.mounted) return false;
  String dir = choice == 'usual' ? usual! : from;
  if (choice == 'to') {
    final String root = await ref.read(storageRootProvider.future);
    if (!context.mounted) return false;
    final String? picked = await pickFolder(
      context,
      ref,
      start: from,
      root: root,
      action: 'Extract here',
    );
    if (picked == null || !context.mounted) return false;
    dir = picked;
    await ref.read(extractTargetsProvider.notifier).remember(from, dir);
    if (!context.mounted) return false;
  }
  final String what = zips.length == 1
      ? zips.single.name
      : Fmt.count(zips.length, 'ZIP');
  final repo = ref.read(filesRepositoryProvider);
  final NativeChannel native = ref.read(nativeChannelProvider);
  final List<String> made = <String>[];
  bool noSpace = false;
  final int failed = await runBatch<FileEntry>(
    context,
    verb: 'Extracting',
    doneVerb: 'Extracted',
    what: what,
    items: zips,
    nameOf: (FileEntry z) => z.name,
    each: (FileEntry z) async {
      try {
        final (String target, int written) = await _extractInto(
          native,
          repo,
          z,
          dir,
        );
        if (written > 0) made.add(target);
      } on NotEnoughSpaceException {
        noSpace = true;
        rethrow;
      }
    },
  );
  _refresh(ref);
  if (context.mounted) {
    final String why = noSpace
        ? 'There isn\'t enough free space.'
        : '${failed == 1 ? 'It' : 'They'} may be damaged.';
    showToast(
      context,
      failed == 0
          ? 'Extracted $what into ${p.basename(dir)}'
          : failed == zips.length
          ? 'Couldn\'t extract $what. $why'
          : 'Couldn\'t extract $failed of $what. $why',
      failed: failed > 0,
      actionLabel: made.isEmpty || dir == from ? null : 'Open',
      onAction: made.isEmpty || dir == from
          ? null
          : () => context.push(
              Uri(
                path: '/files/folder',
                queryParameters: <String, String>{'path': dir},
              ).toString(),
            ),
    );
  }
  // Best-effort, after the toast: each comic's album opens on its first page.
  for (final String target in made) {
    await _coverExtractedComic(ref, target);
  }
  return true;
}

/// Sets the cover of the album Android forms from a freshly extracted comic to
/// its first page — the first image by natural name, the page the ZIP showed —
/// unless the user has already chosen a cover for it. Best-effort: a comic
/// Android has not indexed simply keeps its default cover.
Future<void> _coverExtractedComic(WidgetRef ref, String target) async {
  try {
    // Every image under the extracted folder; a comic's pages may be flat or
    // sit inside one folder.
    final List<String> images = <String>[
      await for (final FileSystemEntity e in Directory(
        target,
      ).list(recursive: true, followLinks: false))
        if (e is File) e.path,
    ];
    final String? pageOne = firstImagePath(images);
    if (pageOne == null) return;
    final String folder = p.dirname(pageOne); // the album's folder on disk
    final String name = p.basename(folder);
    // Let MediaStore see the new pages so they form an album. The scan
    // returns once Android has indexed every page, so one look is enough.
    await ref.read(nativeChannelProvider).scan(images);
    final String root = await ref.read(storageRootProvider.future);
    final String rel = _trimSlashes(p.relative(folder, from: root));
    ref.invalidate(albumsProvider);
    Album? album;
    for (final Album a in await ref.read(albumsProvider.future)) {
      if (a.name != name) continue;
      final String? r = await a.path.relativePathAsync;
      if (r != null && _trimSlashes(r) == rel) {
        album = a;
        break;
      }
    }
    if (album == null) return;
    // Only fill an empty cover; never override one the user chose.
    final AlbumPrefs prefs = await ref.read(albumPrefsProvider.future);
    if (prefs.covers.containsKey(album.id)) return;
    final List<AssetEntity> items = await ref
        .read(mediaRepositoryProvider)
        .albumItems(album);
    if (items.isEmpty) return;
    final String want = p.basename(pageOne);
    final AssetEntity first = items.firstWhere(
      (AssetEntity a) => (a.title ?? '') == want,
      orElse: () =>
          (List<AssetEntity>.of(items)..sort(
                (AssetEntity a, AssetEntity b) =>
                    naturalCompare(a.title ?? '', b.title ?? ''),
              ))
              .first,
    );
    await ref.read(albumPrefsProvider.notifier).setCover(album.id, first.id);
  } on Exception {
    // A cover is a nicety: a folder or library that can't be read leaves
    // the default cover, and never breaks an extraction that worked.
  }
}

/// A relative path without leading or trailing slashes, so a filesystem path
/// and photo_manager's (which carries a trailing slash) compare equal.
String _trimSlashes(String s) => s.replaceAll(RegExp(r'^/+|/+$'), '');
