import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/format/formatters.dart';
import '../../../core/haptics/app_haptics.dart';
import '../../../core/media/empty_albums.dart';
import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/media_tile.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/toast.dart';

/// Names a new album and creates it empty; photos can be added straight
/// away from the album, or later with Add to album.
Future<void> createAlbum(BuildContext context, WidgetRef ref) async {
  final List<Album> albums = await ref.read(albumsProvider.future);
  final List<String> empty = await ref.read(emptyAlbumsProvider.future);
  if (!context.mounted) return;
  final String? name = await promptName(
    context,
    title: 'New album',
    label: 'Album name',
    hint: 'e.g. Holiday 2026',
    confirmLabel: 'Create',
    validate: (String v) => validateFolderName(v, <String>[
      ...albums.map((Album a) => a.name),
      ...empty,
    ]),
  );
  if (name == null || !context.mounted) return;
  await ref.read(emptyAlbumsProvider.notifier).add(name);
  if (!context.mounted) return;
  showToast(context, 'Created $name');
  context.push(
    Uri(
      path: '/albums/empty',
      queryParameters: <String, String>{'name': name},
    ).toString(),
  );
}

/// Picks photos and videos from the library and moves them into [name].
/// Returns whether anything moved.
Future<bool> addPhotosTo(
  BuildContext context,
  WidgetRef ref,
  String name,
) async {
  // The sheet opens at once and loads the library itself. Reading it
  // first kept the tap waiting about 4 s on a full phone, with nothing on
  // screen.
  final List<AssetEntity>? picked = await showAppSheet<List<AssetEntity>>(
    context,
    scrollControlled: true,
    builder: (_) => _Picker(album: name),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return false;
  final bool ok = await ref
      .read(mediaRepositoryProvider)
      .moveTo(picked, albumFolder(name));
  ref.invalidate(albumsProvider);
  ref.invalidate(libraryProvider);
  if (ok) await ref.read(emptyAlbumsProvider.notifier).remove(name);
  if (!context.mounted) return ok;
  if (ok) {
    AppHaptics.success();
    showToast(context, 'Moved ${Fmt.count(picked.length, 'item')} to $name');
  } else {
    showToast(context, 'Nothing was moved.', failed: true);
  }
  return ok;
}

class _Picker extends ConsumerStatefulWidget {
  const _Picker({required this.album});
  final String album;

  @override
  ConsumerState<_Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_Picker> {
  final Set<String> _ids = <String>{};

  static const SliverGridDelegate _gridDelegate =
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      );

  /// Tiles the size of real ones, while the library loads.
  Widget _loading() => Skeletonizer(
    child: GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: _gridDelegate,
      itemCount: 40,
      itemBuilder: (BuildContext context, _) =>
          ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh),
    ),
  );

  Widget _grid(ScrollController scroll, List<AssetEntity> items) =>
      items.isEmpty
      ? const Center(child: Text('There are no photos to add yet.'))
      : GridView.builder(
          controller: scroll,
          gridDelegate: _gridDelegate,
          itemCount: items.length,
          itemBuilder: (BuildContext context, int i) {
            final AssetEntity e = items[i];
            final bool on = _ids.contains(e.id);
            return GestureDetector(
              onTap: () =>
                  setState(() => on ? _ids.remove(e.id) : _ids.add(e.id)),
              child: MediaTile(
                asset: e,
                heroTag: 'picker-${e.id}',
                selecting: true,
                selected: on,
              ),
            );
          },
        );

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<AssetEntity>> library = ref.watch(
      libraryProvider(MediaKind.all),
    );
    final List<AssetEntity> items = library.value ?? const <AssetEntity>[];
    return DraggableSheet(
      initialSize: 0.85,
      maxSize: 0.95,
      builder: (BuildContext context, ScrollController scroll) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Text(
              'Add to ${widget.album}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Expanded(
            child: library.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              loading: _loading,
              error: (_, _) => const Center(
                child: Text('Couldn\'t read your photos and videos.'),
              ),
              data: (List<AssetEntity> items) => _grid(scroll, items),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: FilledButton(
              onPressed: _ids.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(
                      items
                          .where((AssetEntity e) => _ids.contains(e.id))
                          .toList(),
                    ),
              child: Text(
                _ids.isEmpty
                    ? 'Pick photos to move'
                    : 'Move ${Fmt.count(_ids.length, 'item')}',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
