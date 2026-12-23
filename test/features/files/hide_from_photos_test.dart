import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/hidden_folders.dart';
import 'package:fotos/core/theme/app_theme.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:fotos/features/files/presentation/file_actions.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

FileEntry _entry(String path, FileKind kind) => FileEntry(
  path: path,
  name: path.split('/').last,
  kind: kind,
  size: 0,
  modified: DateTime(2026, 12, 7),
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  /// Opens the More menu at Pixel 9 Pro size with a 48 dp navigation bar.
  Future<ProviderContainer> menuFor(WidgetTester tester, FileEntry e) async {
    const double dpr = 2.625;
    tester.view.physicalSize = const Size(412 * dpr, 915 * dpr);
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = const FakeViewPadding(bottom: 48 * dpr);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48 * dpr);
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(
      overrides: [storageRootProvider.overrideWith((Ref ref) async => '/root')],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              ref.watch(storageRootProvider);
              return Scaffold(
                body: TextButton(
                  onPressed: () => showEntryActions(context, ref, e),
                  child: const Text('More'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('a folder can be hidden from Photos and shown again', (
    WidgetTester tester,
  ) async {
    final FileEntry comics = _entry('/root/comics', FileKind.folder);
    final ProviderContainer c = await menuFor(tester, comics);
    await tester.tap(find.text('Hide from Photos'));
    await tester.pumpAndSettle();
    expect(c.read(hiddenFoldersProvider).value, <String>['/root/comics']);
    expect(find.text('comics is hidden from Photos'), findsOneWidget);
    // With its Undo the toast stays 5 s, over the More button.
    await tester.pumpAndSettle(const Duration(seconds: 6));

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in Photos'));
    await tester.pumpAndSettle();
    expect(c.read(hiddenFoldersProvider).value, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('hiding a folder can be undone from its toast', (
    WidgetTester tester,
  ) async {
    final FileEntry comics = _entry('/root/comics', FileKind.folder);
    final ProviderContainer c = await menuFor(tester, comics);
    await tester.tap(find.text('Hide from Photos'));
    await tester.pumpAndSettle();
    expect(c.read(hiddenFoldersProvider).value, <String>['/root/comics']);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(c.read(hiddenFoldersProvider).value, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('removing a folder from the Files tab can be undone', (
    WidgetTester tester,
  ) async {
    final FileEntry comics = _entry('/root/comics/album', FileKind.folder);
    final ProviderContainer c = await menuFor(tester, comics);
    await tester.tap(find.text('Add to Files tab'));
    await tester.pumpAndSettle();
    // Adding needs no Undo; it is one tap to take off again.
    expect(find.text('Undo'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 4));

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from Files tab'));
    await tester.pumpAndSettle();
    expect(c.read(filesTabPinsProvider).value, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(c.read(filesTabPinsProvider).value, <String>['/root/comics/album']);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a file has no Hide from Photos', (WidgetTester tester) async {
    await menuFor(tester, _entry('/root/comics/a.cbz', FileKind.other));
    expect(find.text('Hide from Photos'), findsNothing);
  });

  testWidgets('with the extra row, a folder menu inside another still ends '
      'above the navigation bar', (WidgetTester tester) async {
    await menuFor(tester, _entry('/root/comics/album', FileKind.folder));
    expect(find.text('Hide from Photos'), findsOneWidget);
    final double barTop = 915 - 48;
    expect(tester.getBottomLeft(find.text('Cancel')).dy, lessThan(barTop));
    expect(tester.getBottomLeft(find.text('Delete')).dy, lessThan(barTop));
  });
}
