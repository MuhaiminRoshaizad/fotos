import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_providers.dart';
import 'package:fotos/features/files/presentation/file_job.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import '../../support/fake_media_repository.dart';

/// Counts each write of a list, by key.
final class _Counting extends InMemorySharedPreferencesAsync {
  _Counting() : super.empty();

  final Map<String, int> writes = <String, int>{};

  @override
  Future<bool> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) {
    writes[key] = (writes[key] ?? 0) + 1;
    return super.setStringList(key, value, options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('my.minned.fotos/native');
  late Directory root;
  late _Counting prefs;
  final List<MethodCall> calls = <MethodCall>[];

  setUp(() {
    root = Directory.systemTemp.createTempSync('file_job_settle');
    prefs = _Counting();
    SharedPreferencesAsyncPlatform.instance = prefs;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return switch (call.method) {
            'fileJobStart' || 'fileJobTake' || 'rekeyWidgetAlbum' => null,
            _ => throw MissingPluginException(),
          };
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    root.deleteSync(recursive: true);
  });

  test('a finished move of many folders carries their pins along in one '
      'write, then hands the outcome back', () async {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((Ref ref) async => root.path),
        mediaRepositoryProvider.overrideWithValue(FakeMediaRepository()),
      ],
    );
    addTearDown(c.dispose);
    await c.read(storageRootProvider.future);
    String at(String rel) => p.join(root.path, rel);
    final List<FileTask> tasks = <FileTask>[
      for (int i = 1; i <= 3; i++)
        FileTask(at('comics/Ch $i'), at('comics/Haikyuu/Ch $i')),
    ];
    await c.read(topPinsProvider.future);
    for (final FileTask t in tasks) {
      await c.read(topPinsProvider.notifier).toggle(t.from);
    }
    prefs.writes.clear();
    // Android has moved them by the time it says so.
    for (final FileTask t in tasks) {
      Directory(t.to).createSync(recursive: true);
    }

    final Future<FileJobOutcome?> ending = await c
        .read(fileJobProvider.notifier)
        .start(
          FileJobKind.move,
          tasks,
          const FileJobLabels(
            verb: 'Moving',
            done: 'Moved',
            fail: 'move',
            what: '3 folders',
            place: 'to Haikyuu',
          ),
        );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('fileJobDone', <String, Object?>{
              'id': 9,
              'kind': 'move',
              'labels': <String, String>{
                'verb': 'Moving',
                'done': 'Moved',
                'fail': 'move',
                'what': '3 folders',
                'place': 'to Haikyuu',
              },
              'total': 3,
              'cancelled': false,
              'results': <Map<String, Object?>>[
                for (final FileTask t in tasks)
                  <String, Object?>{
                    'from': t.from,
                    'to': t.to,
                    'ok': true,
                    'count': 20,
                  },
              ],
            }),
          ),
          (_) {},
        );
    final FileJobOutcome? outcome = await ending;

    expect(outcome?.failed, 0);
    expect(
      c.read(topPinsProvider).value,
      unorderedEquals(<String>[for (final FileTask t in tasks) t.to]),
    );
    expect(prefs.writes['files.top'], 1);
    expect(
      calls.where((MethodCall m) => m.method == 'fileJobTake').single.arguments,
      <String, Object>{'id': 9},
    );
    expect(c.read(fileJobProvider), isNull);
  });

  test('the toast says what a job did, and why not', () {
    const FileJobLabels move = FileJobLabels(
      verb: 'Moving',
      done: 'Moved',
      fail: 'move',
      what: '402 folders',
      place: 'to Haikyuu',
    );
    FileJobOutcome o({bool cancelled = false, required List<bool?> ok}) =>
        FileJobOutcome(
          id: 1,
          kind: FileJobKind.move,
          labels: move,
          total: 402,
          cancelled: cancelled,
          results: <FileTaskResult>[
            for (final bool? r in ok)
              FileTaskResult(
                from: 'a',
                to: 'b',
                ok: r ?? false,
                error: r == null
                    ? FileTaskError.cancelled
                    : r
                    ? null
                    : FileTaskError.failed,
              ),
          ],
        );
    expect(
      toldFileJob(o(ok: List<bool>.filled(402, true))).message,
      'Moved 402 folders to Haikyuu',
    );
    expect(
      toldFileJob(o(cancelled: true, ok: <bool?>[true, true, null])).message,
      'Stopped. Moved 2 of 402 folders.',
    );
    final ({String message, bool failed}) bad = toldFileJob(
      o(ok: <bool>[...List<bool>.filled(400, true), false, false]),
    );
    expect(bad.message, "Couldn't move 2 of 402 folders.");
    expect(bad.failed, isTrue);
  });
}
