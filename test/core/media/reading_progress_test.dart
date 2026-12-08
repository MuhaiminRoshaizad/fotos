import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/reading_progress.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late ProviderContainer c;
  late DateTime now;
  ReadingProgressNotifier notifier() =>
      c.read(readingProgressProvider.notifier);
  ChapterProgress? of(String folder) =>
      c.read(readingProgressProvider).value?[folder];

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    now = DateTime(2026, 12, 8, 12);
    c = ProviderContainer(
      overrides: [readingClockProvider.overrideWithValue(() => now)],
    );
    addTearDown(c.dispose);
    await c.read(readingProgressProvider.future);
  });

  test('a chapter remembers the last page seen and how far it is', () async {
    await notifier().seen('Comic/Haikyuu/Ch 038', 4, 20);
    final ChapterProgress p = of('Comic/Haikyuu/Ch 038')!;
    expect(p.page, 4);
    expect(p.total, 20);
    expect(p.read, isFalse);
    expect(p.fraction, closeTo(5 / 20, 1e-9));
  });

  test('reaching the last page marks the chapter read, and it stays read '
      'when paged back', () async {
    await notifier().seen('Comic/Haikyuu/Ch 038', 19, 20);
    expect(of('Comic/Haikyuu/Ch 038')!.read, isTrue);
    await notifier().seen('Comic/Haikyuu/Ch 038', 3, 20);
    expect(of('Comic/Haikyuu/Ch 038')!.read, isTrue);
    expect(of('Comic/Haikyuu/Ch 038')!.page, 3);
  });

  test('mark as read and unread', () async {
    await notifier().markRead(<String>['Comic/Haikyuu/Ch 001']);
    expect(of('Comic/Haikyuu/Ch 001')!.read, isTrue);
    await notifier().markUnread(<String>['Comic/Haikyuu/Ch 001']);
    expect(of('Comic/Haikyuu/Ch 001'), isNull);
  });

  test('the progress survives a restart', () async {
    await notifier().seen('Comic/Haikyuu/Ch 002', 7, 25);
    final ProviderContainer again = ProviderContainer();
    addTearDown(again.dispose);
    final Map<String, ChapterProgress> loaded = await again.read(
      readingProgressProvider.future,
    );
    expect(loaded['Comic/Haikyuu/Ch 002']!.page, 7);
  });

  test('the latest chapter read in a series is the one to continue', () async {
    await notifier().seen('Comic/Haikyuu/Ch 001', 24, 25);
    now = now.add(const Duration(minutes: 5));
    await notifier().seen('Comic/Haikyuu/Ch 002', 3, 25);
    now = now.add(const Duration(minutes: 5));
    await notifier().seen('Comic/Flash/#1', 2, 30);
    final Map<String, ChapterProgress> all = c
        .read(readingProgressProvider)
        .value!;
    expect(lastReadIn(all, 'Comic/Haikyuu'), 'Comic/Haikyuu/Ch 002');
    expect(lastReadIn(all, 'Comic/Flash'), 'Comic/Flash/#1');
    expect(lastReadIn(all, 'Comic/Other'), isNull);
    // Only the series' own chapters, not folders deeper inside them.
    await notifier().seen('Comic/Haikyuu/Ch 002/Extras', 1, 3);
    expect(
      lastReadIn(c.read(readingProgressProvider).value!, 'Comic/Haikyuu'),
      'Comic/Haikyuu/Ch 002',
    );
  });

  test('marking a chapter read by hand does not make it the one to '
      'continue', () async {
    await notifier().seen('Comic/Haikyuu/Ch 002', 15, 25);
    now = now.add(const Duration(minutes: 5));
    await notifier().markRead(<String>['Comic/Haikyuu/Ch 001']);
    expect(
      lastReadIn(c.read(readingProgressProvider).value!, 'Comic/Haikyuu'),
      'Comic/Haikyuu/Ch 002',
    );
  });

  test('progress follows a renamed or moved folder', () async {
    await notifier().seen('Comic/Haikyuu/Ch 001', 5, 25);
    await notifier().follow(<String, String>{'Comic/Haikyuu': 'Comic/HQ'});
    expect(of('Comic/Haikyuu/Ch 001'), isNull);
    expect(of('Comic/HQ/Ch 001')!.page, 5);
  });
}
