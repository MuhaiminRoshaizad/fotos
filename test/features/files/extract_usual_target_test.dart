import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/features/albums/data/galleries.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:fotos/features/files/presentation/file_actions.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

void main() {
  late Directory root;
  late String source;
  final List<String> targets = <String>[];

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    root = Directory.systemTemp.createTempSync('usual_target');
    source = p.join(root.path, 'comics', 'source', 'Haikyuu');
    Directory(source).createSync(recursive: true);
    Directory(
      p.join(root.path, 'comics', 'album', 'Haikyuu'),
    ).createSync(recursive: true);
    Directory(p.join(root.path, 'Other')).createSync();
    File(p.join(source, 'Ch 5.cbz')).writeAsStringSync('zip');
    targets.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('my.minned.fotos/native'),
          (MethodCall call) async {
            switch (call.method) {
              case 'zipEntries':
                return <Map<String, Object>>[
                  <String, Object>{
                    'name': '001.jpg',
                    'size': 1,
                    'isImage': true,
                  },
                ];
              case 'zipInfo':
                return <String, Object>{
                  'files': 1,
                  'bytes': 1,
                  'takeout': false,
                };
              case 'fileJobStart':
                for (final Object? t
                    in (call.arguments as Map<Object?, Object?>)['tasks']!
                        as List<Object?>) {
                  targets.add((t! as Map<Object?, Object?>)['to']! as String);
                }
                return null;
            }
            return null;
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('my.minned.fotos/native'),
          null,
        );
    root.deleteSync(recursive: true);
  });

  /// Opens the Extract sheet for the chapter in comics/source/Haikyuu.
  Future<ProviderContainer> openSheet(
    WidgetTester tester, {
    Future<void> Function(ProviderContainer c)? before,
    FakeMediaRepository? media,
  }) async {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => root.path),
        mediaRepositoryProvider.overrideWithValue(
          media ?? FakeMediaRepository(),
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async => before?.call(c));
    final FileEntry zip = FileEntry(
      path: p.join(source, 'Ch 5.cbz'),
      name: 'Ch 5.cbz',
      kind: FileKind.zip,
      size: 3,
      modified: DateTime(2026, 12, 7),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      extractEntries(context, ref, <FileEntry>[zip]),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    // The folders are looked for on disk before the sheet opens.
    for (
      int i = 0;
      i < 50 && find.text('Extract here').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('with nowhere usual, only Extract here and Extract to show', (
    WidgetTester tester,
  ) async {
    await openSheet(tester);
    expect(find.textContaining('Extract to '), findsNothing);
    expect(find.text('Extract to…'), findsOneWidget);
  });

  testWidgets('a chapter from source/Haikyuu goes straight into the folder '
      'the Haikyuu gallery follows', (WidgetTester tester) async {
    await openSheet(
      tester,
      before: (ProviderContainer c) async {
        await c.read(galleriesProvider.future);
        await c
            .read(galleriesProvider.notifier)
            .follow('Haikyuu', 'comics/album/Haikyuu');
      },
    );
    await tester.tap(find.text('Extract to Haikyuu'));
    for (int i = 0; i < 50 && targets.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
    expect(targets, <String>[
      p.join(root.path, 'comics', 'album', 'Haikyuu', 'Ch 5'),
    ]);
  });

  testWidgets('on a comics shelf, the first chapter of a new series goes '
      'into a folder of its own on the shelf, made for it', (
    WidgetTester tester,
  ) async {
    Directory(
      p.join(root.path, 'comics', 'album', 'Haikyuu'),
    ).deleteSync(recursive: true);
    await openSheet(
      tester,
      media: FakeMediaRepository()
        ..albumList = <Album>[
          Album(
            id: '1',
            name: 'Ch 001',
            count: 1,
            path: AssetPathEntity(id: '1', name: 'Ch 001'),
            cover: AssetEntity(
              id: 'c1',
              typeInt: 1,
              width: 1,
              height: 1,
              relativePath: 'comics/album/Berserk/Ch 001/',
            ),
          ),
        ],
      before: (ProviderContainer c) async {
        await c.read(galleriesProvider.future);
        await c
            .read(galleriesProvider.notifier)
            .follow('comics', 'comics/album');
      },
    );
    await tester.tap(find.text('Extract to Haikyuu'));
    for (int i = 0; i < 50 && targets.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
    expect(targets, <String>[
      p.join(root.path, 'comics', 'album', 'Haikyuu', 'Ch 5'),
    ]);
    expect(
      Directory(p.join(root.path, 'comics', 'album', 'Haikyuu')).existsSync(),
      isTrue,
    );
  });

  testWidgets('with two libraries, a new series goes onto the shelf '
      'beside its source, not the first one followed', (
    WidgetTester tester,
  ) async {
    source = p.join(root.path, 'books', 'source', 'Haikyuu');
    Directory(source).createSync(recursive: true);
    File(p.join(source, 'Ch 5.cbz')).writeAsStringSync('zip');
    Album chapter(String id, String path) => Album(
      id: id,
      name: 'Ch 001',
      count: 1,
      path: AssetPathEntity(id: id, name: 'Ch 001'),
      cover: AssetEntity(
        id: 'c$id',
        typeInt: 1,
        width: 1,
        height: 1,
        relativePath: path,
      ),
    );
    await openSheet(
      tester,
      media: FakeMediaRepository()
        ..albumList = <Album>[
          chapter('1', 'comics/album/Berserk/Ch 001/'),
          chapter('2', 'books/album/Dune/Ch 001/'),
        ],
      before: (ProviderContainer c) async {
        await c.read(galleriesProvider.future);
        await c
            .read(galleriesProvider.notifier)
            .follow('comics', 'comics/album');
        await c.read(galleriesProvider.notifier).follow('books', 'books/album');
      },
    );
    await tester.tap(find.text('Extract to Haikyuu'));
    for (int i = 0; i < 50 && targets.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
    expect(targets, <String>[
      p.join(root.path, 'books', 'album', 'Haikyuu', 'Ch 5'),
    ]);
  });

  testWidgets('the folder last picked for this source comes first', (
    WidgetTester tester,
  ) async {
    await openSheet(
      tester,
      before: (ProviderContainer c) async {
        await c.read(extractTargetsProvider.future);
        await c
            .read(extractTargetsProvider.notifier)
            .remember(source, p.join(root.path, 'Other'));
      },
    );
    expect(find.text('Extract to Other'), findsOneWidget);
  });

  testWidgets(
    'with Extract to Haikyuu added, the More menu of a ZIP still ends '
    'above the navigation bar on the phone',
    (WidgetTester tester) async {
      const double dpr = 2.625;
      tester.view.physicalSize = const Size(412 * dpr, 915 * dpr);
      tester.view.devicePixelRatio = dpr;
      tester.view.padding = const FakeViewPadding(bottom: 48 * dpr);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48 * dpr);
      addTearDown(tester.view.reset);
      final ProviderContainer c = ProviderContainer(
        overrides: [
          storageRootProvider.overrideWith((Ref ref) async => root.path),
          mediaRepositoryProvider.overrideWithValue(FakeMediaRepository()),
        ],
      );
      addTearDown(c.dispose);
      await tester.runAsync(() async {
        await c.read(storageRootProvider.future);
        await c.read(galleriesProvider.future);
        await c
            .read(galleriesProvider.notifier)
            .follow('Haikyuu', 'comics/album/Haikyuu');
      });
      final FileEntry zip = FileEntry(
        path: p.join(source, 'Ch 5.cbz'),
        name: 'Ch 5.cbz',
        kind: FileKind.zip,
        size: 3,
        modified: DateTime(2026, 12, 7),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Consumer(
              builder: (BuildContext context, WidgetRef ref, _) {
                ref.watch(storageRootProvider);
                return Scaffold(
                  body: TextButton(
                    onPressed: () => showEntryActions(context, ref, zip),
                    child: const Text('More'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('More'));
      for (int i = 0; i < 50 && find.text('Cancel').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Extract to Haikyuu'), findsOneWidget);
      const double barTop = 915 - 48;
      expect(tester.getBottomLeft(find.text('Cancel')).dy, lessThan(barTop));
      expect(
        tester.getBottomLeft(find.text('Extract to Haikyuu')).dy,
        lessThan(barTop),
      );
    },
  );
}
