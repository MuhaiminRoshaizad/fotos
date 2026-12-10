import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_repository.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/features/albums/presentation/new_album.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_media_repository.dart';

/// A library that arrives only when [loaded] completes. A cold read of
/// every photo and video takes about 4 s on a full phone.
class _Slow extends FakeMediaRepository {
  final Completer<void> loaded = Completer<void>();

  @override
  Future<List<AssetEntity>> library(
    MediaKind kind, {
    List<String> hiddenFolders = const <String>[],
  }) async {
    await loaded.future;
    return <AssetEntity>[];
  }
}

void main() {
  testWidgets('Add photos opens its sheet before the library has loaded', (
    WidgetTester tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final _Slow library = _Slow();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [mediaRepositoryProvider.overrideWithValue(library)],
        child: MaterialApp(
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) => TextButton(
              onPressed: () => addPhotosTo(context, ref, 'Trip'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Add to Trip'), findsOneWidget);

    library.loaded.complete();
    await tester.pumpAndSettle();
    expect(find.text('There are no photos to add yet.'), findsOneWidget);
  });
}
