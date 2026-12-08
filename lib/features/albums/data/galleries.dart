import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/media_providers.dart';
import '../../../core/media/media_repository.dart';
import '../../../core/media/read_mode.dart';
import '../../../core/storage/preferences.dart';
import 'album_prefs.dart';

/// Gallery ids share the pinned list with album ids, which are numbers, so
/// they carry this prefix.
const String galleryIdPrefix = 'gallery:';

/// An album of albums. It exists only in fotos: the folders on the phone stay
/// where they are, so other apps see no change.
class Gallery {
  const Gallery({
    required this.id,
    required this.name,
    this.albumIds = const <String>[],
    this.order = AlbumsOrder.standard,
    this.folder,
  });

  final String id;
  final String name;
  final List<String> albumIds;

  /// How the albums inside are ordered.
  final AlbumsOrder order;

  /// The folder it follows, as a [readingKey] ("comics/album/Haikyuu"):
  /// every album inside it joins by itself, so a new chapter needs no
  /// adding. Null for a gallery whose albums are picked by hand.
  final String? folder;

  Gallery copyWith({
    String? name,
    List<String>? albumIds,
    AlbumsOrder? order,
    String? folder,
  }) => Gallery(
    id: id,
    name: name ?? this.name,
    albumIds: albumIds ?? this.albumIds,
    order: order ?? this.order,
    folder: folder ?? this.folder,
  );

  Map<String, Object> toJson() => <String, Object>{
    'id': id,
    'name': name,
    'albums': albumIds,
    'order': order.encode(),
    'folder': ?folder,
  };

  static Gallery fromJson(Map<String, Object?> m) => Gallery(
    id: m['id']! as String,
    name: m['name']! as String,
    albumIds: (m['albums'] as List<Object?>? ?? const <Object?>[])
        .cast<String>()
        .toSet()
        .toList(),
    order: m['order'] == null
        ? AlbumsOrder.standard
        : AlbumsOrder.decode(m['order']! as String),
    folder: m['folder'] as String?,
  );
}

/// [galleries] with every album of [albums] that sits inside a followed
/// folder added to the gallery following it, and taken out of any other.
/// The same list when nothing joined, so callers can skip saving.
List<Gallery> adoptFollowed(List<Gallery> galleries, List<Album> albums) {
  final Map<String, List<String>> joining = <String, List<String>>{};
  for (final Album a in albums) {
    final String? rel = a.cover?.relativePath;
    if (rel == null) continue;
    final String key = readingKey(rel);
    for (final Gallery g in galleries) {
      final String? f = g.folder;
      if (f == null || g.albumIds.contains(a.id)) continue;
      if (key == f || key.startsWith('$f/')) {
        (joining[g.id] ??= <String>[]).add(a.id);
      }
    }
  }
  if (joining.isEmpty) return galleries;
  final Set<String> moving = <String>{
    for (final List<String> ids in joining.values) ...ids,
  };
  return <Gallery>[
    for (final Gallery g in galleries)
      g.copyWith(
        albumIds: <String>[
          for (final String id in g.albumIds)
            if (!moving.contains(id)) id,
          ...?joining[g.id],
        ],
      ),
  ];
}

/// The one gallery that follows no folder and holds every album inside
/// [folder] (a [readingKey]) that is in any gallery, if there is one.
Gallery? holderOf(List<Gallery> galleries, List<Album> albums, String folder) {
  Gallery? holder;
  for (final Album a in albums) {
    final String? rel = a.cover?.relativePath;
    if (rel == null) continue;
    final String key = readingKey(rel);
    if (key != folder && !key.startsWith('$folder/')) continue;
    final Gallery? g = galleryOf(galleries, a.id);
    if (g == null) continue;
    if (g.folder != null || (holder != null && holder.id != g.id)) {
      return null;
    }
    holder = g;
  }
  return holder;
}

/// The gallery [albumId] is in, if any. An album is in one gallery at most.
Gallery? galleryOf(List<Gallery> galleries, String albumId) {
  for (final Gallery g in galleries) {
    if (g.albumIds.contains(albumId)) return g;
  }
  return null;
}

/// The user's galleries, kept in preferences in the order they were made.
class GalleriesNotifier extends AsyncNotifier<List<Gallery>> {
  static const String _key = 'albums.galleries';

  @override
  Future<List<Gallery>> build() async {
    final String? raw = await ref.watch(preferencesProvider).getString(_key);
    if (raw == null) return const <Gallery>[];
    final List<Gallery> saved = <Gallery>[
      for (final Object? g in jsonDecode(raw) as List<Object?>)
        Gallery.fromJson(g! as Map<String, Object?>),
    ];
    if (!saved.any((Gallery g) => g.folder != null)) return saved;
    final List<Album>? albums = _followAlbums();
    return albums == null ? saved : adoptFollowed(saved, albums);
  }

  bool _following = false;

  /// From now on, adds a followed folder's new albums each time the albums
  /// are read. Only galleries following a folder need the album list, so
  /// the rest never ask for it. Returns the albums already read, if any.
  List<Album>? _followAlbums() {
    if (!_following) {
      _following = true;
      ref.listen(albumsProvider, (_, AsyncValue<List<Album>> next) {
        final List<Album>? albums = next.value;
        final List<Gallery>? now = state.value;
        if (albums == null || now == null) return;
        final List<Gallery> adopted = adoptFollowed(now, albums);
        if (!identical(adopted, now)) _save(adopted);
      });
    }
    return ref.read(albumsProvider).value;
  }

  List<Gallery> get _now => state.value ?? const <Gallery>[];

  Future<void> _save(List<Gallery> next) async {
    state = AsyncData<List<Gallery>>(next);
    await ref
        .read(preferencesProvider)
        .setString(
          _key,
          jsonEncode(<Object>[for (final Gallery g in next) g.toJson()]),
        );
  }

  /// [galleries] with [albumIds] taken out of every one of them.
  List<Gallery> _without(List<Gallery> galleries, List<String> albumIds) =>
      <Gallery>[
        for (final Gallery g in galleries)
          g.copyWith(
            albumIds: <String>[
              for (final String id in g.albumIds)
                if (!albumIds.contains(id)) id,
            ],
          ),
      ];

  /// Makes a gallery holding [albumIds], taking them out of any other one.
  /// Returns its id.
  Future<String> create(String name, List<String> albumIds) async {
    // The clock can read the same twice in quick succession, so step past
    // an id already in use.
    int n = DateTime.now().microsecondsSinceEpoch;
    while (_now.any((Gallery g) => g.id == '$galleryIdPrefix$n')) {
      n++;
    }
    final String id = '$galleryIdPrefix$n';
    await _save(<Gallery>[
      ..._without(_now, albumIds),
      Gallery(id: id, name: name, albumIds: albumIds),
    ]);
    return id;
  }

  /// Makes a gallery named [name] that follows [folder] (a [readingKey]),
  /// with the albums inside it now, in name order as chapters are read.
  /// When the albums inside already sit in one gallery made by hand, that
  /// gallery follows the folder instead, keeping its name and order.
  /// Returns its id.
  Future<String> follow(String name, String folder) async {
    _followAlbums();
    final List<Album> inside = await ref.read(albumsProvider.future);
    final Gallery? holder = holderOf(_now, inside, folder);
    if (holder != null) {
      await _save(
        adoptFollowed(<Gallery>[
          for (final Gallery g in _now)
            g.id == holder.id ? g.copyWith(folder: folder) : g,
        ], inside),
      );
      return holder.id;
    }
    final String id = await create(name, const <String>[]);
    final List<Gallery> withFolder = <Gallery>[
      for (final Gallery g in _now)
        g.id == id
            ? g.copyWith(
                folder: folder,
                order: const AlbumsOrder(AlbumsOrderBy.name),
              )
            : g,
    ];
    await _save(adoptFollowed(withFolder, inside));
    return id;
  }

  /// Keeps a followed folder renamed or moved from [from] to [to], or one
  /// inside it; both are [readingKey]s.
  Future<void> followFolder(String from, String to) async {
    String? moved(String? f) => f == null
        ? null
        : f == from
        ? to
        : f.startsWith('$from/')
        ? '$to${f.substring(from.length)}'
        : f;
    if (!_now.any((Gallery g) => moved(g.folder) != g.folder)) return;
    await _save(<Gallery>[
      for (final Gallery g in _now) g.copyWith(folder: moved(g.folder)),
    ]);
  }

  /// Puts [albumIds] into gallery [id], taking them out of any other one.
  Future<void> add(String id, List<String> albumIds) => _save(<Gallery>[
    for (final Gallery g in _without(_now, albumIds))
      g.id == id
          ? g.copyWith(albumIds: <String>[...g.albumIds, ...albumIds])
          : g,
  ]);

  /// Takes [albumId] out of whichever gallery holds it.
  Future<void> remove(String albumId) =>
      _save(_without(_now, <String>[albumId]));

  Future<void> rename(String id, String name) => _save(<Gallery>[
    for (final Gallery g in _now) g.id == id ? g.copyWith(name: name) : g,
  ]);

  Future<void> setOrder(String id, AlbumsOrder order) => _save(<Gallery>[
    for (final Gallery g in _now) g.id == id ? g.copyWith(order: order) : g,
  ]);

  /// Removes the gallery; its albums go back to the Albums tab.
  Future<void> delete(String id) => _save(<Gallery>[
    for (final Gallery g in _now)
      if (g.id != id) g,
  ]);

  /// Follows albums whose folders were renamed or moved, from each old id
  /// in [moved] to its new one.
  Future<void> rekey(Map<String, String> moved) => _save(<Gallery>[
    for (final Gallery g in _now)
      g.copyWith(
        albumIds: <String>{
          for (final String id in g.albumIds) moved[id] ?? id,
        }.toList(),
      ),
  ]);
}

final AsyncNotifierProvider<GalleriesNotifier, List<Gallery>>
galleriesProvider = AsyncNotifierProvider<GalleriesNotifier, List<Gallery>>(
  GalleriesNotifier.new,
);
