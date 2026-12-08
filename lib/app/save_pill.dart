import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/video_editor/domain/save_estimate.dart';
import '../features/video_editor/presentation/save_job.dart';
import '../features/video_editor/presentation/save_progress.dart';
import '../features/video_editor/presentation/save_ring.dart';
import 'work_pill.dart';

/// A video save hidden to run in the background: the video's name and the
/// time left, ticking down each second between progress reports.
class SavePill extends ConsumerStatefulWidget {
  const SavePill({super.key});

  @override
  ConsumerState<SavePill> createState() => _SavePillState();
}

class _SavePillState extends ConsumerState<SavePill> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final SaveJob? job = ref.watch(saveJobProvider);
    if (job == null) return const SizedBox.shrink();
    return WorkPill(
      heroTag: saveHeroTag,
      percent: job.percent,
      title: 'Saving ${job.name}',
      detail: job.percent >= 100
          ? 'Finishing'
          : '${job.percent}% · '
                '${timeLeft(ref.read(saveJobProvider.notifier).left)}',
      label: 'Saving ${job.name}. Show progress',
      onTap: () => showSaveDialog(context),
    );
  }
}
