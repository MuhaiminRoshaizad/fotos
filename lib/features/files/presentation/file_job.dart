import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/media/media_providers.dart';
import '../../../core/platform/native_channel.dart';
import '../../albums/presentation/albums_providers.dart'
    show nativeChannelProvider;
import 'file_follow.dart';
import 'files_providers.dart';

/// What a file job does. The names are what Android is sent.
enum FileJobKind { move, copy, extract }

/// The words for a job: [verb] "Moving", [done] "Moved", [fail] "move",
/// [what] "402 folders" and [place] "to Haikyuu".
@immutable
class FileJobLabels {
  const FileJobLabels({
    required this.verb,
    required this.done,
    required this.fail,
    required this.what,
    required this.place,
  });

  factory FileJobLabels.fromMap(Map<Object?, Object?> m) => FileJobLabels(
    verb: m['verb']! as String,
    done: m['done']! as String,
    fail: m['fail']! as String,
    what: m['what']! as String,
    place: m['place']! as String,
  );

  final String verb;
  final String done;
  final String fail;
  final String what;
  final String place;

  Map<String, String> toMap() => <String, String>{
    'verb': verb,
    'done': done,
    'fail': fail,
    'what': what,
    'place': place,
  };
}

/// One piece of a job: [from] moved or copied to [to], or the ZIP [from]
/// extracted into [to] with [strip] taken off each entry name. [to] must be
/// free; nothing is written over.
@immutable
class FileTask {
  const FileTask(this.from, this.to, {this.strip = ''});

  final String from;
  final String to;
  final String strip;

  Map<String, String> toMap() => <String, String>{
    'from': from,
    'to': to,
    'strip': strip,
  };
}

enum FileTaskError { cancelled, noSpace, failed }

/// How one [FileTask] went: [count] files moved, copied or written, or why
/// not.
@immutable
class FileTaskResult {
  const FileTaskResult({
    required this.from,
    required this.to,
    required this.ok,
    this.count = 0,
    this.error,
    this.message,
  });

  factory FileTaskResult.fromMap(Map<Object?, Object?> m) => FileTaskResult(
    from: m['from']! as String,
    to: m['to']! as String,
    ok: m['ok'] == true,
    count: (m['count'] as num?)?.toInt() ?? 0,
    error: switch (m['error']) {
      null => null,
      'cancelled' => FileTaskError.cancelled,
      'no_space' => FileTaskError.noSpace,
      _ => FileTaskError.failed,
    },
    message: m['message'] as String?,
  );

  final String from;
  final String to;
  final bool ok;
  final int count;
  final FileTaskError? error;
  final String? message;
}

/// How a job ended. A stopped job lists only the tasks it started.
@immutable
class FileJobOutcome {
  const FileJobOutcome({
    required this.id,
    required this.kind,
    required this.labels,
    required this.total,
    required this.cancelled,
    required this.results,
  });

  factory FileJobOutcome.fromMap(Map<Object?, Object?> m) => FileJobOutcome(
    id: (m['id']! as num).toInt(),
    kind: FileJobKind.values.byName(m['kind']! as String),
    labels: FileJobLabels.fromMap(m['labels']! as Map<Object?, Object?>),
    total: (m['total']! as num).toInt(),
    cancelled: m['cancelled'] == true,
    results: <FileTaskResult>[
      for (final Object? r in m['results']! as List<Object?>)
        FileTaskResult.fromMap(r! as Map<Object?, Object?>),
    ],
  );

  final int id;
  final FileJobKind kind;
  final FileJobLabels labels;
  final int total;
  final bool cancelled;
  final List<FileTaskResult> results;

  Iterable<FileTaskResult> get succeeded =>
      results.where((FileTaskResult r) => r.ok);

  /// Tasks that went wrong; those a stop cut short or never reached don't
  /// count.
  int get failed =>
      results
          .where(
            (FileTaskResult r) => !r.ok && r.error != FileTaskError.cancelled,
          )
          .length +
      (cancelled ? 0 : total - results.length);
}

/// What fotos says when a job ends: [failed] for the red toast.
({String message, bool failed}) toldFileJob(FileJobOutcome o) {
  final FileJobLabels l = o.labels;
  final int done = o.succeeded.length;
  if (o.cancelled) {
    return (
      message: done == 0
          ? 'Stopped. Nothing was ${l.done.toLowerCase()}.'
          : 'Stopped. ${l.done} $done of ${l.what}.',
      failed: false,
    );
  }
  final int failed = o.failed;
  if (failed == 0) {
    return (message: '${l.done} ${l.what} ${l.place}', failed: false);
  }
  final bool noSpace = o.results.any(
    (FileTaskResult r) => r.error == FileTaskError.noSpace,
  );
  final String why = noSpace
      ? " There isn't enough free space."
      : o.kind == FileJobKind.extract
      ? ' ${failed == 1 ? 'It' : 'They'} may be damaged.'
      : '';
  return (
    message: o.total == 1
        ? "Couldn't ${l.fail} ${l.what}.$why"
        : "Couldn't ${l.fail} $failed of ${l.what}.$why",
    failed: true,
  );
}

/// The folder a finished extraction is worth opening at: the comic itself
/// for one ZIP, or the folder they all went into when that is somewhere
/// else. Null for moves and copies, and when nothing came out.
String? openAfter(FileJobOutcome o) {
  if (o.kind != FileJobKind.extract || o.succeeded.isEmpty) return null;
  final FileTaskResult first = o.succeeded.first;
  if (o.total == 1) return first.to;
  final String dir = p.dirname(first.to);
  return dir == p.dirname(first.from) ? null : dir;
}

/// The job under way, as the dialog, pill and ring show it: task [done] of
/// [total] is [part] (0 to 1) through, on [name].
@immutable
class FileJob {
  const FileJob({
    required this.kind,
    required this.labels,
    required this.total,
    this.done = 0,
    this.part = 0,
    this.name = '',
    this.hidden = false,
  });

  final FileJobKind kind;
  final FileJobLabels labels;
  final int total;
  final int done;
  final double part;
  final String name;
  final bool hidden;

  /// Every task has run; what is left is telling Android and fotos.
  bool get finishing => done >= total;

  /// How far the whole job has got, 0 to 1.
  double get fraction =>
      total == 0 ? 1 : ((done + part) / total).clamp(0.0, 1.0);

  FileJob copyWith({int? done, double? part, String? name, bool? hidden}) =>
      FileJob(
        kind: kind,
        labels: labels,
        total: total,
        done: done ?? this.done,
        part: part ?? this.part,
        name: name ?? this.name,
        hidden: hidden ?? this.hidden,
      );
}

/// Thrown by [FileJobNotifier.start] while another job runs.
class FileJobBusy implements Exception {
  const FileJobBusy();
}

final fileJobProvider = NotifierProvider<FileJobNotifier, FileJob?>(
  FileJobNotifier.new,
);

/// The one move, copy or extraction at a time, for the whole app. Android
/// runs it in a service that outlasts any screen, so its state lives here.
/// Null while nothing runs.
class FileJobNotifier extends Notifier<FileJob?> {
  late NativeChannel _native;
  Completer<FileJobOutcome?>? _waiting;
  final Completer<void> _ready = Completer<void>();
  final Set<int> _ended = <int>{};
  final StreamController<FileJobOutcome> _outcomes =
      StreamController<FileJobOutcome>.broadcast();
  final StreamController<FileJobOutcome> _hiddenEnds =
      StreamController<FileJobOutcome>.broadcast();

  @override
  FileJob? build() {
    _native = ref.watch(nativeChannelProvider);
    final StreamSubscription<Object?> progress = _native
        .events('fileJobProgress')
        .listen(_report);
    final StreamSubscription<Object?> done = _native
        .events('fileJobDone')
        .listen(
          (Object? m) =>
              _end(FileJobOutcome.fromMap(m! as Map<Object?, Object?>)),
        );
    ref.onDispose(() {
      progress.cancel();
      done.cancel();
    });
    unawaited(_pickUp());
    return null;
  }

  /// Completes once fotos knows what Android was doing when it started.
  Future<void> get ready => _ready.future;

  /// Every job's end, once settled; the dialog shows it.
  Stream<FileJobOutcome> get outcomes => _outcomes.stream;

  /// The ends of jobs nobody was waiting for (hidden, or picked up after
  /// fotos came back), for the app to tell.
  Stream<FileJobOutcome> get hiddenEnds => _hiddenEnds.stream;

  /// Starts [tasks] in Android. Completes once started, with how the job
  /// will end: its outcome, or null if it is hidden first. Throws
  /// [FileJobBusy] while another job runs.
  Future<Future<FileJobOutcome?>> start(
    FileJobKind kind,
    List<FileTask> tasks,
    FileJobLabels labels,
  ) async {
    if (state != null) throw const FileJobBusy();
    try {
      await _native.invoke<void>('fileJobStart', <String, Object>{
        'kind': kind.name,
        'tasks': <Map<String, String>>[
          for (final FileTask t in tasks) t.toMap(),
        ],
        'labels': labels.toMap(),
      });
    } on PlatformException catch (e) {
      if (e.code == 'busy') throw const FileJobBusy();
      rethrow;
    }
    state = FileJob(kind: kind, labels: labels, total: tasks.length);
    final Completer<FileJobOutcome?> done = Completer<FileJobOutcome?>();
    _waiting = done;
    return done.future;
  }

  /// Leaves the job to run in the background: whoever waits for it hears
  /// null, and its end comes through [hiddenEnds]. Asks for leave to show
  /// notifications, which follow it outside fotos.
  void hide() {
    final FileJob? job = state;
    if (job == null || job.hidden) return;
    state = job.copyWith(hidden: true);
    final Completer<FileJobOutcome?>? waiting = _waiting;
    _waiting = null;
    waiting?.complete(null);
    unawaited(
      _native.invoke<void>('askNotifications').catchError((Object _) {}),
    );
  }

  /// Stops after the file in hand; the task it belongs to is undone.
  Future<void> cancel() => _native.invoke<void>('fileJobCancel');

  /// A fotos opened again shows a job still running, as a hidden one, and
  /// settles one that ended while it was away.
  Future<void> _pickUp() async {
    try {
      final Map<Object?, Object?>? s = await _native
          .invoke<Map<Object?, Object?>>('fileJobStatus');
      if (s != null) {
        if (s['running'] == true && state == null) {
          state = FileJob(
            kind: FileJobKind.values.byName(s['kind']! as String),
            labels: FileJobLabels.fromMap(
              s['labels']! as Map<Object?, Object?>,
            ),
            total: (s['total']! as num).toInt(),
            done: (s['done']! as num).toInt(),
            part: (s['part']! as num).toDouble(),
            name: s['name']! as String,
            hidden: true,
          );
        }
        final Object? outcome = s['outcome'];
        if (outcome is Map<Object?, Object?>) {
          unawaited(_end(FileJobOutcome.fromMap(outcome)));
        }
      }
    } on PlatformException {
      // Nothing to pick up.
    } on MissingPluginException {
      // Widget tests run without the Android side.
    }
    if (!_ready.isCompleted) _ready.complete();
  }

  /// Brings fotos up to date with what moved or appeared: pins, sorts,
  /// galleries and albums follow a move, the lists reload, and each
  /// extracted comic's album gets its first page as cover.
  Future<void> _settle(FileJobOutcome o) async {
    final ProviderContainer c = ref.container;
    try {
      if (o.kind == FileJobKind.move) {
        await followRenamed(c, <String, String>{
          for (final FileTaskResult r in o.succeeded) r.from: r.to,
        });
      }
    } on Exception {
      // The files have moved regardless; only what follows them is behind.
    }
    c
      ..invalidate(folderProvider)
      ..invalidate(storageStatsProvider)
      ..invalidate(libraryProvider)
      ..invalidate(albumsProvider);
    if (o.kind == FileJobKind.extract) {
      await coverExtractedComics(c, <String>[
        for (final FileTaskResult r in o.succeeded)
          if (r.count > 0) r.to,
      ]);
    }
  }

  void _report(Object? m) {
    final FileJob? job = state;
    if (job == null || m is! Map<Object?, Object?>) return;
    state = job.copyWith(
      done: (m['done']! as num).toInt(),
      part: (m['part']! as num).toDouble(),
      name: m['name']! as String,
    );
  }

  Future<void> _end(FileJobOutcome outcome) async {
    // The event and a pick-up can both bring the same end.
    if (!_ended.add(outcome.id)) return;
    final FileJob? job = state;
    // Shown as finishing while settling, which can take a while for a big
    // move.
    if (job != null) state = job.copyWith(done: job.total, part: 0);
    await _settle(outcome);
    try {
      await _native.invoke<void>('fileJobTake', <String, Object>{
        'id': outcome.id,
      });
    } on PlatformException {
      // Left for the next launch, which settles it again; following a move
      // twice changes nothing.
    } on MissingPluginException {
      // Widget tests run without the Android side.
    }
    state = null;
    _outcomes.add(outcome);
    final Completer<FileJobOutcome?>? done = _waiting;
    _waiting = null;
    if (done != null) {
      done.complete(outcome);
    } else {
      _hiddenEnds.add(outcome);
    }
  }
}
