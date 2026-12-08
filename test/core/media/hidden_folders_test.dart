import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/hidden_folders.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/media/photo_manager_repository.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

AssetEntity _item(String id, String folder, {int type = 1}) => AssetEntity(
  id: id,
  typeInt: type,
  width: 100,
  height: 100,
  relativePath: '$folder/',
  title: '$id.jpg',
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('the home screen widget is told the hidden folders on launch and '
      'after each change', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final List<Object?> told = <Object?>[];
    const MethodChannel native = MethodChannel('my.minned.fotos/native');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (MethodCall call) async {
          if (call.method == 'setWidgetHiddenFolders') {
            told.add((call.arguments as Map<Object?, Object?>)['paths']);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(native, null),
    );
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(hiddenFoldersProvider.future);
    await c.read(hiddenFoldersProvider.notifier).toggle('/sd/comics');
    await Future<void>.delayed(Duration.zero);
    expect(told, <Object?>[
      <Object?>[],
      <Object?>['/sd/comics'],
    ]);
  });

  test('the query leaves out each folder by the start of its full path', () {
    expect(PhotoManagerRepository.notInside(const <String>[]), '');
    expect(
      PhotoManagerRepository.notInside(const <String>[
        '/storage/emulated/0/comics',
        "/storage/emulated/0/Tom's",
      ]),
      "COALESCE(instr(_data, '/storage/emulated/0/comics/'), 0) != 1 AND "
      "COALESCE(instr(_data, '/storage/emulated/0/Tom''s/'), 0) != 1",
    );
  });

  test('a folder name that only starts the same is not inside', () {
    const List<String> hidden = <String>['/storage/emulated/0/comics'];
    expect(isUnderAny('/storage/emulated/0/comics/a/1.jpg', hidden), isTrue);
    expect(isUnderAny('/storage/emulated/0/comics2/1.jpg', hidden), isFalse);
  });

  test('a hidden folder leaves the Photos tab, and every folder inside it, '
      'but not Videos', () async {
    final FakeMediaRepository repo = FakeMediaRepository(
      items: <AssetEntity>[
        _item('cat', 'DCIM/Camera'),
        _item('page', 'comics/album/Haikyuu Ch 001'),
        _item('clip', 'comics/album', type: 2),
      ],
    );
    final ProviderContainer c = ProviderContainer(
      overrides: [mediaRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    Future<List<String>> ids(MediaKind k) async {
      // Listened to, as a tab would, so it stays alive while it loads.
      final ProviderSubscription<AsyncValue<List<AssetEntity>>> sub = c.listen(
        libraryProvider(k),
        (_, _) {},
      );
      addTearDown(sub.close);
      return <String>[
        for (final AssetEntity e in await c.read(libraryProvider(k).future))
          e.id,
      ];
    }

    expect(await ids(MediaKind.photos), <String>['cat', 'page']);
    await c
        .read(hiddenFoldersProvider.notifier)
        .toggle('/storage/emulated/0/comics');
    expect(await ids(MediaKind.photos), <String>['cat']);
    expect(await ids(MediaKind.videos), <String>['clip']);
  });

  test('the hidden folder follows a rename', () async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(hiddenFoldersProvider.future);
    await c.read(hiddenFoldersProvider.notifier).toggle('/s/comics');
    await c.read(hiddenFoldersProvider.notifier).follow(<String, String>{
      '/s/comics': '/s/Comic',
    });
    expect(c.read(hiddenFoldersProvider).value, <String>['/s/Comic']);
  });
}
