import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/work_ring.dart';
import 'save_job.dart';
import 'save_progress.dart';

/// Ties the save pill under a page to the ring in a viewer opened over it,
/// so one turns into the other as the viewer opens and closes.
const String saveHeroTag = 'background-save';

/// The video save in a viewer's top bar while it runs hidden; nothing
/// otherwise.
class SaveRing extends ConsumerWidget {
  const SaveRing({super.key, required this.flies});

  /// See [WorkRing.flies].
  final bool flies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SaveJob? job = ref.watch(saveJobProvider);
    if (job == null || !job.hidden) return const SizedBox.shrink();
    return WorkRing(
      heroTag: saveHeroTag,
      percent: job.percent,
      label: 'Saving ${job.name}, ${job.percent}%. Show progress',
      onTap: () => showSaveDialog(context),
      flies: flies,
    );
  }
}
