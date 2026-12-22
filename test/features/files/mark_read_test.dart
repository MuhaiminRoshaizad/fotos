import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/read_mode.dart';
import 'package:fotos/core/media/reading_progress.dart';
import 'package:fotos/core/theme/app_theme.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:fotos/features/files/presentation/file_actions.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Haikyuu's chapters are read as a strip; the camera's are photos.
class _Modes extends ReadModesNotifier {
  @override
  Future<Map<String, ReadMode>> build() async => <String, ReadMode>{
    'comics/album/Haikyuu/Ch 001': ReadMode.strip,
  };
}

FileEntry _folder(String path) => FileEntry(
  path: path,
  name: path.split('/').last,
  kind: FileKind.folder,
  size: 0,
  modified: DateTime(2026, 12, 8),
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
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => '/root'),
        readModesProvider.overrideWith(_Modes.new),
      ],
    );
    addTearDown(c.dispose);
    await c.read(readModesProvider.future);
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

  testWidgets('a chapter folder can be marked read and unread from Files', (
    WidgetTester tester,
  ) async {
    final ProviderContainer c = await menuFor(
      tester,
      _folder('/root/comics/album/Haikyuu/Ch 001'),
    );
    await tester.tap(find.text('Mark as read'));
    await tester.pumpAndSettle();
    expect(
      c
          .read(readingProgressProvider)
          .value?['comics/album/Haikyuu/Ch 001']
          ?.read,
      isTrue,
    );
    expect(find.text('Marked Ch 001 as read'), findsOneWidget);
    // With its Undo the toast stays 5 s, over the More button.
    await tester.pumpAndSettle(const Duration(seconds: 6));

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as unread'));
    await tester.pumpAndSettle();
    expect(c.read(readingProgressProvider).value, isEmpty);
    expect(find.text('Marked Ch 001 as unread'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('with Mark as read added, the menu still ends above the '
      'navigation bar', (WidgetTester tester) async {
    await menuFor(tester, _folder('/root/comics/album/Haikyuu/Ch 001'));
    expect(find.text('Mark as read'), findsOneWidget);
    const double barTop = 915 - 48;
    expect(tester.getBottomLeft(find.text('Cancel')).dy, lessThan(barTop));
    expect(tester.getBottomLeft(find.text('Delete')).dy, lessThan(barTop));
  });

  testWidgets('a folder looked through as photos has no Mark as read', (
    WidgetTester tester,
  ) async {
    await menuFor(tester, _folder('/root/DCIM/Camera'));
    expect(find.text('Mark as read'), findsNothing);
  });
}
