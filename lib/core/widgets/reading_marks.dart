import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../media/reading_progress.dart';
import '../theme/app_tokens.dart';

/// What a screen reader adds to a chapter tile's label for [p].
String readingLabel(ChapterProgress? p) {
  if (p == null) return '';
  if (p.read) return ', read';
  return ', page ${p.page + 1} of ${p.total}';
}

/// How far a chapter or a series has been read, over its tile's picture: a
/// green tick at the top right once finished, a bar along the bottom while
/// started, nothing before it is opened. Goes in a Stack that fills the
/// picture.
class ReadingMarks extends StatelessWidget {
  /// A chapter's marks, from its [progress].
  ReadingMarks({super.key, required ChapterProgress? progress, this.right = 0})
    : read = progress?.read ?? false,
      fraction = progress == null || progress.read || progress.total <= 0
          ? null
          : progress.fraction;

  /// A series' marks: [read] once every chapter is, else a bar for
  /// [fraction] of it, or nothing while [fraction] is null.
  const ReadingMarks.series({
    super.key,
    required this.read,
    required this.fraction,
    this.right = 0,
  });

  final bool read;

  /// The part read, for the bar; null shows no bar.
  final double? fraction;

  /// Room kept at the right for a badge already there, such as a pin.
  final double right;

  @visibleForTesting
  static const Key barKey = Key('reading-bar');
  @visibleForTesting
  static const Key trackKey = Key('reading-track');

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.disableAnimationsOf(context);
    final Duration time = still ? Duration.zero : AppMotion.medium;
    final double? f = read ? null : fraction;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned(
          right: AppSpacing.sm + right,
          top: AppSpacing.sm,
          child: AnimatedSwitcher(
            duration: time,
            switchInCurve: AppMotion.decelerate,
            transitionBuilder: (Widget child, Animation<double> a) =>
                ScaleTransition(
                  scale: a,
                  child: FadeTransition(opacity: a, child: child),
                ),
            child: read ? const _Tick() : const SizedBox.shrink(),
          ),
        ),
        if (f != null)
          Positioned(
            left: AppSpacing.sm,
            right: AppSpacing.sm,
            bottom: AppSpacing.sm,
            child: _Bar(fraction: f, time: time),
          ),
      ],
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: CupertinoColors.systemGreen.resolveFrom(context),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        CupertinoIcons.checkmark_alt,
        size: AppIconSize.badge,
        color: CupertinoColors.white,
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.time});

  final double fraction;
  final Duration time;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ClipRRect(
      key: ReadingMarks.trackKey,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: ColoredBox(
        // A dark veil, so the track shows over light and dark pages alike.
        color: Colors.black.withValues(alpha: 0.45),
        child: SizedBox(
          height: 4,
          child: Align(
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: fraction),
              duration: time,
              curve: AppMotion.decelerate,
              builder: (BuildContext context, double f, Widget? _) =>
                  FractionallySizedBox(
                    key: ReadingMarks.barKey,
                    widthFactor: f,
                    heightFactor: 1,
                    child: ColoredBox(color: cs.primary),
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
