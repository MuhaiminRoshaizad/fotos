import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../core/format/formatters.dart';
import '../../../core/haptics/app_haptics.dart';
import '../../../core/media/hidden_folders.dart';
import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/media/reading_progress.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/batch_progress.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/sort_sheet.dart';
import '../../../core/widgets/toast.dart';
import '../../albums/data/galleries.dart';
import '../../albums/presentation/album_sheets.dart' show toggleRead;
import '../../albums/presentation/album_tiles.dart' show galleryLocation;
import '../domain/file_entry.dart';
import 'file_follow.dart';
import 'file_job.dart';
import 'file_job_dialog.dart';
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
      : readingKeyAt(entry.path, root);
  final Map<String, ReadMode> modes = await ref.read(readModesProvider.future);
  await ref.read(galleriesProvider.future);
  final bool chapter = readAsComic(
    modes,
    key,
    shelves: ref.read(shelvesProvider),
  );
  final bool read =
      chapter &&
      ((await ref.read(readingProgressProvider.future))[key]?.read ?? false);
  Gallery? following;
  String? series;
  final List<Gallery> galleries = await ref.read(galleriesProvider.future);
  for (final Gallery g in galleries) {
    if (key != null && g.folder == key) following = g;
  }
  // A series on a comics shelf opens its page there; making it a gallery
  // of its own would take its chapters off the shelf.
  final int cut = key?.lastIndexOf('/') ?? -1;
  if (following == null && cut > 0) {
    final String parent = key!.substring(0, cut);
    for (final Gallery g in galleries) {
      if (g.folder != parent) continue;
      final List<Album> albums = await ref.read(albumsProvider.future);
      final Shelf shelf = shelve(parent, <Album>[
        for (final Album a in albums)
          if (g.albumIds.contains(a.id)) a,
      ]);
      if (shelf.series.containsKey(entry.name)) {
        following = g;
        series = entry.name;
      }
    }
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
      if (chapter)
        SheetChoice<String>('read', read ? 'Mark as unread' : 'Mark as read'),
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
    case 'read':
      await toggleRead(context, ref, key!, entry.name);
    case 'viewContents':
      context.push(
        Uri(
          path: '/files/zip',
          queryParameters: <String, String>{'path': entry.path},
        ).toString(),
      );
    case 'usual':
      await _extract(context, ref, <FileEntry>[entry], usual!);
    case 'extractHere':
      await _extract(context, ref, <FileEntry>[entry], p.dirname(entry.path));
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
        await _extract(context, ref, <FileEntry>[entry], dir);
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
        unawaited(context.push(galleryLocation(following.id, series: series)));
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
      // One tap takes thousands of pictures out of Photos, and the folder
      // is hard to find again, so it can be undone.
      final HiddenFoldersNotifier folders = ref.read(
        hiddenFoldersProvider.notifier,
      );
      final List<String> before = await ref.read(hiddenFoldersProvider.future);
      await folders.toggle(entry.path);
      say(
        hidden
            ? '${entry.name} is back in Photos'
            : '${entry.name} is hidden from Photos',
        actionLabel: 'Undo',
        onAction: () => folders.restore(before),
      );
    case 'tab':
      final FilesTabPinsNotifier pins = ref.read(filesTabPinsProvider.notifier);
      final List<String> before = await ref.read(filesTabPinsProvider.future);
      await pins.toggle(entry.path);
      say(
        onTab
            ? (onFilesTab
                  ? 'Unpinned ${entry.name}'
                  : 'Removed ${entry.name} from the Files tab')
            : (onFilesTab
                  ? 'Pinned ${entry.name}'
                  : 'Added ${entry.name} to the Files tab'),
        // Adding it back by hand means finding it at its depth again.
        actionLabel: onTab ? 'Undo' : null,
        onAction: onTab ? () => pins.restore(before) : null,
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
    await followRenamed(providers, <String, String>{entry.path: to});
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
  final Set<String> taken = await ref
      .read(filesRepositoryProvider)
      .namesIn(dir);
  if (!context.mounted) return false;
  final List<FileTask> tasks = <FileTask>[];
  for (final FileEntry e in entries) {
    final String name = uniqueName(e.name, taken);
    taken.add(name);
    tasks.add(FileTask(e.path, p.join(dir, name)));
  }
  await _runJob(
    context,
    ref,
    move ? FileJobKind.move : FileJobKind.copy,
    tasks,
    FileJobLabels(
      verb: move ? 'Moving' : 'Copying',
      done: move ? 'Moved' : 'Copied',
      fail: move ? 'move' : 'copy',
      what: describeEntries(entries),
      place: 'to ${p.basename(dir)}',
    ),
  );
  return true;
}

/// Runs a file job from [context] and tells how it ended, unless it was
/// hidden, when the app tells it instead.
Future<void> _runJob(
  BuildContext context,
  WidgetRef ref,
  FileJobKind kind,
  List<FileTask> tasks,
  FileJobLabels labels,
) async {
  final OverlayState overlay = Overlay.of(context, rootOverlay: true);
  final GoRouter? router = GoRouter.maybeOf(context);
  final FileJobOutcome? outcome = await runFileJob(
    context,
    ref,
    kind,
    tasks,
    labels,
  );
  if (outcome == null || !overlay.mounted) return;
  tellFileJob(overlay.context, outcome, overlay: overlay, router: router);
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

/// Where a ZIP from [from] usually goes: the folder the last one from there
/// was extracted to, else the folder of a followed gallery with the same
/// name (comics/source/Haikyuu to comics/album/Haikyuu), else a folder of
/// that name on a comics shelf, made on the first extract
/// (comics/source/Berserk to comics/album/Berserk). Null when none of
/// these fits or the only one is [from] itself.
Future<String?> _usualTarget(WidgetRef ref, String from) async {
  final String? kept = (await ref.read(extractTargetsProvider.future))[from];
  final String name = p.basename(from);
  final List<Gallery> galleries = await ref.read(galleriesProvider.future);
  final List<String> named = <String>[
    for (final Gallery g in galleries)
      if (g.folder != null && p.basename(g.folder!) == name) g.folder!,
  ];
  final List<Gallery> followed = <Gallery>[
    for (final Gallery g in galleries)
      if (g.folder != null) g,
  ];
  final List<Album> albums = followed.isEmpty
      ? const <Album>[]
      : await ref.read(albumsProvider.future);
  final List<String> shelves = <String>[
    for (final Gallery g in followed)
      if (shelve(g.folder!, <Album>[
        for (final Album a in albums)
          if (g.albumIds.contains(a.id)) a,
      ]).series.isNotEmpty)
        '${g.folder!}/$name',
  ];
  final String? root = named.isEmpty && shelves.isEmpty
      ? null
      : await ref.read(storageRootProvider.future);
  String abs(String key) => p.joinAll(<String>[root!, ...key.split('/')]);
  // With two libraries (comics/source beside comics/album, books/source
  // beside books/album) a chapter goes to the one its source sits in.
  final List<String> at = root == null
      ? const <String>[]
      : p.split(p.relative(from, from: root));
  int shared(String key) {
    final List<String> parts = key.split('/');
    int n = 0;
    while (n < parts.length && n < at.length && parts[n] == at[n]) {
      n++;
    }
    return n;
  }

  // Nearest first; equally near ones keep the galleries' order.
  List<String> nearest(List<String> keys) {
    final List<int> order = List<int>.generate(keys.length, (int i) => i)
      ..sort((int a, int b) {
        final int by = shared(keys[b]).compareTo(shared(keys[a]));
        return by != 0 ? by : a.compareTo(b);
      });
    return <String>[for (final int i in order) keys[i]];
  }

  for (final String dir in <String>[
    ?kept,
    for (final String f in nearest(named)) abs(f),
  ]) {
    if (dir != from && await Directory(dir).exists()) return dir;
  }
  for (final String f in nearest(shelves)) {
    if (abs(f) != from) return abs(f);
  }
  return null;
}

/// "Extract to Haikyuu".
String _usualLabel(String dir) => 'Extract to ${p.basename(dir)}';

/// Extracts [zips] into [dir], each into a new folder named after it
/// (numbered if taken). A ZIP that holds one folder around everything, as a
/// comic zipped as its folder does, has that folder dropped rather than
/// nested. Photos and videos inside are scanned, so the folders show up in
/// Albums.
Future<void> _extract(
  BuildContext context,
  WidgetRef ref,
  List<FileEntry> zips,
  String dir,
) async {
  final NativeChannel native = ref.read(nativeChannelProvider);
  // A new series' folder on a comics shelf is made by its first extract.
  await Directory(dir).create(recursive: true);
  final Set<String> taken = await ref
      .read(filesRepositoryProvider)
      .namesIn(dir);
  // Each ZIP's list of entries, read side by side: one by one made a few
  // hundred ZIPs wait before the dialog came up.
  final List<String?> tops = await Future.wait(<Future<String?>>[
    for (final FileEntry z in zips)
      native
          .zipEntries(z.path)
          .then(
            (List<ZipEntry> es) =>
                sharedTopFolder(<String>[for (final ZipEntry e in es) e.name]),
          )
          .catchError((Object _) => null),
  ]);
  if (!context.mounted) return;
  final List<FileTask> tasks = <FileTask>[];
  for (int i = 0; i < zips.length; i++) {
    final String folder = uniqueName(
      p.basenameWithoutExtension(zips[i].name),
      taken,
    );
    taken.add(folder);
    tasks.add(
      FileTask(zips[i].path, p.join(dir, folder), strip: tops[i] ?? ''),
    );
  }
  await _runJob(
    context,
    ref,
    FileJobKind.extract,
    tasks,
    FileJobLabels(
      verb: 'Extracting',
      done: 'Extracted',
      fail: 'extract',
      what: zips.length == 1 ? zips.single.name : Fmt.count(zips.length, 'ZIP'),
      place: 'into ${p.basename(zips.length == 1 ? tasks.single.to : dir)}',
    ),
  );
}

/// Extracts every ZIP in [zips], each into its own folder named after it,
/// beside the ZIPs, in the usual folder, or in a folder the user picks.
/// Returns whether it ran (false when dismissed).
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
  await _extract(context, ref, zips, dir);
  return true;
}
