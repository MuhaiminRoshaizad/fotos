import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/files/presentation/file_job.dart';
import '../features/files/presentation/file_job_dialog.dart';
import '../features/files/presentation/file_job_ring.dart';
import 'work_pill.dart';

/// A move, copy or extraction hidden to run in the background: what it
/// is doing, and which of its tasks it is on.
class FileJobPill extends ConsumerWidget {
  const FileJobPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FileJob? job = ref.watch(fileJobProvider);
    if (job == null) return const SizedBox.shrink();
    final String title = '${job.labels.verb} ${job.labels.what}';
    final int percent = (job.fraction * 100).floor();
    return WorkPill(
      heroTag: fileJobHeroTag,
      percent: job.finishing ? 100 : percent,
      title: title,
      detail: job.finishing
          ? 'Finishing'
          : job.total > 1
          ? '${job.done + 1} of ${job.total}'
                '${job.name.isEmpty ? '' : ' · ${job.name}'}'
          : '$percent%',
      label: '$title. Show progress',
      onTap: () => showFileJobDialog(context),
    );
  }
}
