import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/app/app.dart';
import 'package:fotos/app/file_job_pill.dart';
import 'package:fotos/core/media/empty_albums.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/features/albums/data/album_prefs.dart';
import 'package:fotos/features/files/presentation/file_job.dart';
import 'package:fotos/features/files/presentation/file_job_dialog.dart';

import '../../support/fake_media_repository.dart';

class _NoEmpty extends EmptyAlbumsNotifier {
  @override
  Future<List<String>> build() async => const <String>[];
}

class _NoPrefs extends AlbumPrefsNotifier {
  @override
  Future<AlbumPrefs> build() async => const AlbumPrefs();
}

void main() {
  const MethodChannel channel = MethodChannel('my.minned.fotos/native');
  final List<String> calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call.method);
          return switch (call.method) {
            'fileJobStart' || 'fileJobTake' || 'askNotifications' => null,
            // Elsewhere, as if Android were not there.
            _ => throw MissingPluginException(),
          };
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  /// An event from Android, as FileJob sends it.
  Future<void> event(String method, Object? arg) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, arg),
            ),
            (_) {},
          );

  Future<ProviderContainer> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          mediaRepositoryProvider.overrideWithValue(FakeMediaRepository()),
          emptyAlbumsProvider.overrideWith(_NoEmpty.new),
          albumPrefsProvider.overrideWith(_NoPrefs.new),
        ],
        child: const FotosApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(FotosApp)));
  }

  testWidgets('a hidden file job shows as a pill clear of the nav bar, '
      'which brings its dialog back', (WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(412, 915) * 2.625
      ..devicePixelRatio = 2.625
      ..padding = const FakeViewPadding(bottom: 48 * 2.625)
      ..viewPadding = const FakeViewPadding(bottom: 48 * 2.625);
    addTearDown(tester.view.reset);
    final ProviderContainer c = await open(tester);
    expect(find.byType(FileJobPill), findsNothing);

    await c.read(fileJobProvider.notifier).start(
      FileJobKind.move,
      <FileTask>[
        for (int i = 1; i <= 402; i++) FileTask('/s/Ch $i', '/s/H/Ch $i'),
      ],
      const FileJobLabels(
        verb: 'Moving',
        done: 'Moved',
        fail: 'move',
        what: '402 folders',
        place: 'to H',
      ),
    );
    c.read(fileJobProvider.notifier).hide();
    await event('fileJobProgress', <String, Object>{
      'done': 119,
      'part': 0.0,
      'name': 'Ch 120',
    });
    await tester.pumpAndSettle();
    expect(find.byType(FileJobPill), findsOneWidget);
    expect(find.text('Moving 402 folders'), findsOneWidget);
    expect(find.text('120 of 402 · Ch 120'), findsOneWidget);
    expect(tester.getRect(find.byType(FileJobPill)).bottom, lessThan(915 - 48));

    await tester.tap(find.byType(FileJobPill));
    await tester.pumpAndSettle();
    expect(find.byType(FileJobDialog), findsOneWidget);
    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(find.byType(FileJobDialog), findsNothing);
    expect(find.byType(FileJobPill), findsOneWidget);
  });

  testWidgets('a hidden job that ends says so in a toast on whatever is '
      'showing', (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    const FileJobLabels copy = FileJobLabels(
      verb: 'Copying',
      done: 'Copied',
      fail: 'copy',
      what: '3 items',
      place: 'to Backup',
    );
    await c.read(fileJobProvider.notifier).start(FileJobKind.copy, <FileTask>[
      for (int i = 1; i <= 3; i++) FileTask('/s/$i.jpg', '/s/Backup/$i.jpg'),
    ], copy);
    c.read(fileJobProvider.notifier).hide();
    await tester.pumpAndSettle();
    expect(find.byType(FileJobPill), findsOneWidget);

    await event('fileJobDone', <String, Object?>{
      'id': 3,
      'kind': 'copy',
      'labels': copy.toMap(),
      'total': 3,
      'cancelled': false,
      'results': <Map<String, Object?>>[
        for (int i = 1; i <= 3; i++)
          <String, Object?>{
            'from': '/s/$i.jpg',
            'to': '/s/Backup/$i.jpg',
            'ok': true,
            'count': 1,
          },
      ],
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Copied 3 items to Backup'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(find.byType(FileJobPill), findsNothing);
  });
}
