import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/app_haptics.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/batch_progress.dart';
import '../../../core/widgets/toast.dart';
import 'file_job.dart';

/// Runs [tasks] as a file job behind its dialog, which shows how far it has
/// got and can stop it or hide it to run in the background. Returns the
/// outcome once the dialog has shown it and closed, or null when the job was
/// hidden (its end is told by the app then) or could not start because
/// another one is running (said in a toast here).
Future<FileJobOutcome?> runFileJob(
  BuildContext context,
  WidgetRef ref,
  FileJobKind kind,
  List<FileTask> tasks,
  FileJobLabels labels,
) async {
  final OverlayState overlay = Overlay.of(context, rootOverlay: true);
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  late final Future<FileJobOutcome?> ending;
  try {
    ending = await ref
        .read(fileJobProvider.notifier)
        .start(kind, tasks, labels);
  } on FileJobBusy {
    unawaited(AppHaptics.error());
    if (context.mounted) {
      showToast(
        context,
        'Another move, copy or extraction is still running.',
        failed: true,
        overlay: overlay,
      );
    }
    return null;
  }
  if (!navigator.mounted) return ending;
  // Closes itself once the job has ended and been shown, or is hidden.
  final Future<void> closed = navigator.push(
    fileJobDialogRoute(navigator.context),
  );
  final FileJobOutcome? outcome = await ending;
  await closed;
  return outcome;
}

/// Tells how job [o] ended in a toast on [overlay], with Open for an
/// extraction's folder when [router] can get there.
void tellFileJob(
  BuildContext context,
  FileJobOutcome o, {
  required OverlayState overlay,
  GoRouter? router,
}) {
  final ({String message, bool failed}) told = toldFileJob(o);
  final String? open = router == null ? null : openAfter(o);
  showToast(
    context,
    told.message,
    failed: told.failed,
    overlay: overlay,
    actionLabel: open == null ? null : 'Open',
    onAction: open == null
        ? null
        : () => router!.push(
            Uri(
              path: '/files/folder',
              queryParameters: <String, String>{'path': open},
            ).toString(),
          ),
  );
}

/// The job's dialog as a route, opened already asking whether to stop when
/// [ask].
CupertinoDialogRoute<void> fileJobDialogRoute(
  BuildContext context, {
  bool ask = false,
}) => CupertinoDialogRoute<void>(
  context: context,
  builder: (BuildContext ctx) =>
      PopScope(canPop: false, child: FileJobDialog(ask: ask)),
);

/// Brings back the dialog of the job under way, from its pill or ring.
Future<void> showFileJobDialog(BuildContext context) {
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(fileJobDialogRoute(navigator.context));
}

/// Requests from outside the dialog (the notification's Stop...) for it to
/// ask whether to stop. Each request is a new number.
final fileJobStopAskProvider = NotifierProvider<FileJobStopAskNotifier, int>(
  FileJobStopAskNotifier.new,
);

class FileJobStopAskNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void ask() => state++;
}

/// How far the job has got, with Cancel and Hide. Cancel asks first, in the
/// same dialog. At the end it shows the tick (or the warning) briefly, as
/// every batch dialog does, then closes.
class FileJobDialog extends ConsumerStatefulWidget {
  const FileJobDialog({super.key, this.ask = false});

  /// Opens on the question, as the notification's Stop... asks.
  final bool ask;

  static int _open = 0;

  /// Whether one is open, so a request to ask turns it rather than opening
  /// a second.
  static bool get isOpen => _open > 0;

  @override
  ConsumerState<FileJobDialog> createState() => _FileJobDialogState();
}

class _FileJobDialogState extends ConsumerState<FileJobDialog> {
  late bool _asking = widget.ask;
  bool _stopping = false;
  bool _closed = false;
  FileJobOutcome? _outcome;
  StreamSubscription<FileJobOutcome>? _sub;

  @override
  void initState() {
    super.initState();
    FileJobDialog._open++;
    _sub = ref.read(fileJobProvider.notifier).outcomes.listen(_ended);
  }

  @override
  void dispose() {
    FileJobDialog._open--;
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _ended(FileJobOutcome o) async {
    // Stopped: the toast says what was done; no tick for it.
    if (o.cancelled) return _close();
    // Let the bar reach the end, then show the outcome long enough to read.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() => _outcome = o);
    unawaited(o.failed == 0 ? AppHaptics.success() : AppHaptics.error());
    await Future<void>.delayed(const Duration(milliseconds: 850));
    _close();
  }

  /// Closes this dialog, and only this one.
  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    if (route == null) return;
    route.isCurrent
        ? Navigator.of(context).pop()
        : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final FileJob? job = ref.watch(fileJobProvider);
    ref.listen<int>(fileJobStopAskProvider, (int? _, int _) {
      if (!_asking && !_stopping) setState(() => _asking = true);
    });
    final FileJobOutcome? outcome = _outcome;
    if (outcome != null) return _finished(outcome);
    // Ended before this showed, or ended stopped: nothing left to show.
    if (job == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return const SizedBox.shrink();
    }
    final bool asking = _asking && !_stopping && !job.finishing;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.short,
      child: KeyedSubtree(
        key: ValueKey<bool>(asking),
        child: asking ? _confirm(job) : _progress(job),
      ),
    );
  }

  Widget _finished(FileJobOutcome o) {
    final bool ok = o.failed == 0;
    return CupertinoAlertDialog(
      title: Text(
        ok
            ? '${o.labels.done} ${o.labels.what}'
            : o.total == 1
            ? 'Couldn\'t finish'
            : '${o.failed} of ${o.total} failed',
      ),
      content: BatchContent(finished: true, ok: ok, bar: const SizedBox()),
    );
  }

  /// Whether to stop, and what stopping keeps.
  Widget _confirm(FileJob job) {
    final String verb = job.labels.verb;
    return CupertinoAlertDialog(
      title: Text('Stop ${verb.toLowerCase()}?'),
      content: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Text(switch (job.kind) {
          FileJobKind.move =>
            'What has moved stays moved. The rest stays where it is.',
          FileJobKind.copy =>
            'Copies already made are kept. The one in progress is removed.',
          FileJobKind.extract =>
            'ZIPs already extracted are kept. The one in progress is '
                'removed.',
        }),
      ),
      actions: <Widget>[
        // iOS bolds the safe choice when the other destroys.
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => setState(() => _asking = false),
          child: Text('Keep ${verb.toLowerCase()}'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () {
            setState(() => _stopping = true);
            unawaited(ref.read(fileJobProvider.notifier).cancel());
          },
          child: Text('Stop ${verb.toLowerCase()}'),
        ),
      ],
    );
  }

  Widget _progress(FileJob job) {
    final bool finishing = job.finishing || _stopping;
    final Color secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return CupertinoAlertDialog(
      title: Text(
        _stopping ? 'Stopping' : '${job.labels.verb} ${job.labels.what}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          BatchContent(
            finished: false,
            ok: true,
            bar: BatchBar(
              value: finishing ? null : job.fraction,
              count: _stopping
                  ? null
                  : finishing
                  ? 'Finishing…'
                  : job.total > 1
                  ? '${job.done + 1} of ${job.total}'
                  : null,
              name: finishing || job.name.isEmpty ? null : job.name,
            ),
          ),
          Text(
            _stopping
                ? 'This closes once it has stopped.'
                : 'Hide this to keep using your phone. It carries on.',
            style: TextStyle(color: secondary),
          ),
        ],
      ),
      actions: <Widget>[
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: finishing ? null : () => setState(() => _asking = true),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () {
            ref.read(fileJobProvider.notifier).hide();
            _close();
          },
          child: const Text('Hide'),
        ),
      ],
    );
  }
}
