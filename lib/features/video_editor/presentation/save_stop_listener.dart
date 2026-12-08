import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/stop_ask_listener.dart';
import 'save_job.dart';
import 'save_progress.dart';

/// The video save's notification Stop..., asked in fotos.
class SaveStopListener extends StatelessWidget {
  const SaveStopListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => StopAskListener(
    event: 'askStopSave',
    launchMethod: 'launchAsksStop',
    ready: (WidgetRef ref) => ref.read(saveJobProvider.notifier).ready,
    running: (WidgetRef ref) => ref.read(saveJobProvider) != null,
    isOpen: () => SavingDialog.isOpen,
    turnOpen: (WidgetRef ref) => ref.read(saveStopAskProvider.notifier).ask(),
    route: (BuildContext context) => saveDialogRoute(context, ask: true),
    child: child,
  );
}
