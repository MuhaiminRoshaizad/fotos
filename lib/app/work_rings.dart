import 'package:flutter/material.dart';

import '../features/files/presentation/file_job_ring.dart';
import '../features/video_editor/presentation/save_ring.dart';

/// Whatever runs hidden in the background, as rings in a viewer's top bar:
/// a video save, a file job, or both.
class WorkRings extends StatelessWidget {
  const WorkRings({super.key, required this.flies});

  /// False while the viewer's bar is hidden; see [SaveRing.flies].
  final bool flies;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      SaveRing(flies: flies),
      FileJobRing(flies: flies),
    ],
  );
}
