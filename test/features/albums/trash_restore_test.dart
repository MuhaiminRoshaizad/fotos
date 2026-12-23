import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/core/platform/native_channel.dart';
import 'package:fotos/features/albums/presentation/albums_providers.dart';
import 'package:fotos/features/albums/presentation/trash_screen.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../support/fake_media_repository.dart';

/// Records what was restored and trashed again.
class _Trash extends FakeMediaRepository {
  final List<List<String>> restored = <List<String>>[];
  final List<List<String>> trashed = <List<String>>[];

  @override
  Future<List<String>> restoreFromTrash(List<AssetEntity> items) async {
    final List<String> ids = items.map((AssetEntity e) => e.id).toList();
    restored.add(ids);
    return ids;
  }

  @override
  Future<List<String>> moveToTrash(List<AssetEntity> items) async {
    final List<String> ids = items.map((AssetEntity e) => e.id).toList();
    trashed.add(ids);
    return ids;
  }
}

TrashedItem _item(String id) => TrashedItem(
  id: id,
  name: '$id.jpg',
  video: false,
  expires: DateTime.now().add(const Duration(days: 20)),
  size: 1000,
  width: 10,
  height: 10,
  duration: Duration.zero,
);

void main() {
  late _Trash repo;

  Future<void> open(WidgetTester tester) async {
    repo = _Trash();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaRepositoryProvider.overrideWithValue(repo),
          trashProvider.overrideWith(
            (Ref ref) async => <TrashedItem>[_item('a'), _item('b')],
          ),
        ],
        // Pushed over a first page: the back button needs somewhere to go.
        child: MaterialApp(
          initialRoute: '/trash',
          routes: <String, WidgetBuilder>{
            '/': (_) => const SizedBox(),
            '/trash': (_) => const TrashScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Restore all asks first, and Undo sends them back', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Restore all'));
    await tester.pumpAndSettle();
    expect(find.text('Restore 2 items?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.restored, isEmpty);

    await tester.tap(find.text('Restore all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore all').last);
    await tester.pumpAndSettle();
    expect(repo.restored, <List<String>>[
      <String>['a', 'b'],
    ]);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.trashed, <List<String>>[
      <String>['a', 'b'],
    ]);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('restoring one needs no question but offers Undo', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.tap(find.textContaining(RegExp(r'^\d+ d$')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(repo.restored.single.length, 1);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.trashed, repo.restored);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
