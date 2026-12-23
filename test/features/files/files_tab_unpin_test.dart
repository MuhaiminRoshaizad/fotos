import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/platform/native_channel.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:fotos/features/files/presentation/files_screen.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Granted extends FilesAccessNotifier {
  @override
  Future<bool> build() async => true;
}

/// Lets real file reads finish, then draws; the folder's shimmer never
/// settles while they wait under the test clock.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  for (int i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('swiping a pin off the Files tab says so, with Undo', (
    WidgetTester tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final Directory root = Directory.systemTemp.createTempSync('fotos_pins');
    addTearDown(() => root.deleteSync(recursive: true));
    final String album = '${root.path}/comics/album';
    Directory(album).createSync(recursive: true);
    const double dpr = 2.625;
    tester.view.physicalSize = const Size(412 * dpr, 915 * dpr);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(
      overrides: [
        filesAccessProvider.overrideWith(_Granted.new),
        storageRootProvider.overrideWith((Ref ref) async => root.path),
        storageStatsProvider.overrideWith(
          (Ref ref) async => const StorageStats(total: 100, free: 50),
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.read(filesTabPinsProvider.future);
      await c.read(filesTabPinsProvider.notifier).toggle(album);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: FilesScreen()),
      ),
    );
    await _settle(tester);
    expect(find.text('album'), findsOneWidget);

    await tester.fling(find.text('album'), const Offset(-200, 0), 1000);
    await _settle(tester);
    await tester.tap(find.text('Remove'));
    await _settle(tester);
    expect(c.read(filesTabPinsProvider).value, isEmpty);
    expect(find.text('Unpinned album'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(c.read(filesTabPinsProvider).value, <String>[album]);
    expect(find.text('album'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await _settle(tester);
  });
}
