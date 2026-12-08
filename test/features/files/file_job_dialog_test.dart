import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/theme/app_theme.dart';
import 'package:fotos/features/files/presentation/file_job.dart';
import 'package:fotos/features/files/presentation/file_job_dialog.dart';

const FileJobLabels _labels = FileJobLabels(
  verb: 'Moving',
  done: 'Moved',
  fail: 'move',
  what: '3 folders',
  place: 'to Haikyuu',
);

const List<FileTask> _tasks = <FileTask>[
  FileTask('/s/Ch 001', '/s/Haikyuu/Ch 001'),
  FileTask('/s/Ch 002', '/s/Haikyuu/Ch 002'),
  FileTask('/s/Ch 003', '/s/Haikyuu/Ch 003'),
];

/// A scaler like Android 14's: small text grows by the whole factor,
/// large text by less.
class _Damped extends TextScaler {
  const _Damped(this.factor);
  final double factor;

  @override
  double scale(double fontSize) =>
      fontSize * (fontSize > 20 ? 1 + (factor - 1) / 2 : factor);

  @override
  double get textScaleFactor => factor;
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
            'fileJobStart' ||
            'fileJobCancel' ||
            'fileJobTake' ||
            'askNotifications' => null,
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

  Map<String, Object?> outcome({required bool cancelled, int ok = 3}) =>
      <String, Object?>{
        'id': 7,
        // Told as a copy: settling a move follows it on the disk, which a
        // test's fake clock never lets answer. The dialog is the same.
        'kind': 'copy',
        'labels': _labels.toMap(),
        'total': 3,
        'cancelled': cancelled,
        'results': <Map<String, Object?>>[
          for (int i = 0; i < ok; i++)
            <String, Object?>{
              'from': _tasks[i].from,
              'to': _tasks[i].to,
              'ok': true,
              'count': 20,
            },
          if (cancelled)
            <String, Object?>{
              'from': _tasks[ok].from,
              'to': _tasks[ok].to,
              'ok': false,
              'error': 'cancelled',
            },
        ],
      };

  /// Starts the move from a page and returns how runFileJob ended.
  Future<Future<FileJobOutcome?>> start(
    WidgetTester tester, {
    TextScaler? text,
  }) async {
    late BuildContext ctx;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: text ?? TextScaler.noScaling),
            child: child!,
          ),
          home: Consumer(
            builder: (BuildContext c, WidgetRef r, _) {
              ctx = c;
              ref = r;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    final Future<FileJobOutcome?> ran = runFileJob(
      ctx,
      ref,
      FileJobKind.move,
      _tasks,
      _labels,
    );
    await tester.pump();
    await event('fileJobProgress', <String, Object>{
      'done': 1,
      'part': 0.0,
      'name': 'Ch 002',
    });
    await tester.pumpAndSettle();
    return ran;
  }

  testWidgets('the dialog counts the tasks, and Hide leaves the job running', (
    WidgetTester tester,
  ) async {
    final Future<FileJobOutcome?> ran = await start(tester);
    expect(find.text('Moving 3 folders'), findsOneWidget);
    expect(find.text('2 of 3'), findsOneWidget);
    expect(find.text('Ch 002'), findsOneWidget);

    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(find.byType(FileJobDialog), findsNothing);
    expect(await ran, isNull);
    expect(calls, contains('askNotifications'));
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    expect(c.read(fileJobProvider)?.hidden, isTrue);
  });

  testWidgets('Cancel asks first in the same dialog, and Stop stops', (
    WidgetTester tester,
  ) async {
    final Future<FileJobOutcome?> ran = await start(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Stop moving?'), findsOneWidget);
    expect(calls, isNot(contains('fileJobCancel')));

    await tester.tap(find.text('Keep Moving'));
    await tester.pumpAndSettle();
    expect(find.text('Moving 3 folders'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop Moving'));
    // The bar runs without an end while stopping, so it never settles.
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls, contains('fileJobCancel'));
    expect(find.text('Stopping'), findsOneWidget);
    // Nothing carries on now, so the dialog must not say it does.
    expect(find.textContaining('carries on'), findsNothing);
    expect(find.text('This closes once it has stopped.'), findsOneWidget);

    await event('fileJobDone', outcome(cancelled: true, ok: 1));
    await tester.pumpAndSettle();
    expect(find.byType(FileJobDialog), findsNothing);
    final FileJobOutcome? o = await ran;
    expect(o?.cancelled, isTrue);
    expect(o?.succeeded.length, 1);
    expect(o?.failed, 0);
    expect(calls, contains('fileJobTake'));
  });

  testWidgets('a finished job shows the tick, then closes', (
    WidgetTester tester,
  ) async {
    final Future<FileJobOutcome?> ran = await start(tester);
    await event('fileJobDone', outcome(cancelled: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Moved 3 folders'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.checkmark_circle_fill), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(find.byType(FileJobDialog), findsNothing);
    expect((await ran)?.failed, 0);
  });

  testWidgets('the dialog clears a 48 dp nav bar on a 412x915 phone at '
      'large text', (WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(412, 915) * 2.625
      ..devicePixelRatio = 2.625
      ..padding = const FakeViewPadding(bottom: 48 * 2.625)
      ..viewPadding = const FakeViewPadding(bottom: 48 * 2.625);
    addTearDown(tester.view.reset);
    await start(tester, text: const _Damped(2));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Hide')).bottom, lessThan(915 - 48));
    expect(tester.getRect(find.text('Moving 3 folders')).top, greaterThan(0));
  });
}
