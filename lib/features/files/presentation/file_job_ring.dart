import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/work_ring.dart';
import 'file_job.dart';
import 'file_job_dialog.dart';

/// Ties a hidden file job's pill to its ring in a viewer opened over it.
const String fileJobHeroTag = 'background-files';

/// The move, copy or extraction in a viewer's top bar while it runs
/// hidden; nothing otherwise.
class FileJobRing extends ConsumerWidget {
  const FileJobRing({super.key, required this.flies});

  /// See [WorkRing.flies].
  final bool flies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FileJob? job = ref.watch(fileJobProvider);
    if (job == null || !job.hidden) return const SizedBox.shrink();
    final int percent = (job.fraction * 100).floor();
    return WorkRing(
      heroTag: fileJobHeroTag,
      percent: job.finishing ? 100 : percent,
      label: '${job.labels.verb} ${job.labels.what}, $percent%. Show progress',
      onTap: () => showFileJobDialog(context),
      flies: flies,
    );
  }
}
