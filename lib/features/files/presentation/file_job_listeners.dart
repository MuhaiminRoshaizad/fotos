import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart' show rootNavigatorKey, routerProvider;
import '../../../app/stop_ask_listener.dart';
import '../../../core/haptics/app_haptics.dart';
import 'file_job.dart';
import 'file_job_dialog.dart';

/// A file job's notification Stop..., asked in fotos.
class FileJobStopListener extends StatelessWidget {
  const FileJobStopListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => StopAskListener(
    event: 'askStopFileJob',
    launchMethod: 'launchAsksStopFiles',
    ready: (WidgetRef ref) => ref.read(fileJobProvider.notifier).ready,
    running: (WidgetRef ref) => ref.read(fileJobProvider) != null,
    isOpen: () => FileJobDialog.isOpen,
    turnOpen: (WidgetRef ref) =>
        ref.read(fileJobStopAskProvider.notifier).ask(),
    route: (BuildContext context) => fileJobDialogRoute(context, ask: true),
    child: child,
  );
}

/// Tells how a file job nobody was waiting for ended (one hidden, or one
/// that ended while fotos was away), on whatever is showing. Outside fotos,
/// Android's notification tells it instead.
class FileJobEndListener extends ConsumerStatefulWidget {
  const FileJobEndListener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<FileJobEndListener> createState() => _FileJobEndListenerState();
}

class _FileJobEndListenerState extends ConsumerState<FileJobEndListener> {
  StreamSubscription<FileJobOutcome>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(fileJobProvider.notifier).hiddenEnds.listen(_tell);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _tell(FileJobOutcome o) {
    if (!o.cancelled) {
      unawaited(o.failed == 0 ? AppHaptics.success() : AppHaptics.error());
    }
    // The root navigator's own context sits above its overlay, so the
    // overlay is handed over directly.
    final NavigatorState? root = rootNavigatorKey.currentState;
    final OverlayState? overlay = root?.overlay;
    if (root == null || overlay == null || !root.mounted) return;
    tellFileJob(
      root.context,
      o,
      overlay: overlay,
      router: ref.read(routerProvider),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
