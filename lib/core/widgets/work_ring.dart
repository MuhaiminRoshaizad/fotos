import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';

import '../media/media_flight.dart';
import '../theme/app_tokens.dart';

/// Background work's progress as a ring: filling to [percent], spinning
/// once it reaches 100 and the work is finishing.
class WorkRingIndicator extends StatelessWidget {
  const WorkRingIndicator({
    super.key,
    required this.percent,
    this.size = 28,
    this.track,
  });

  final int percent;
  final double size;

  /// The unfilled part; the theme's raised surface when null.
  final Color? track;

  /// The ring's line, the same at every size so nothing thickens or thins
  /// as a pill turns into a viewer's ring.
  static const double stroke = 3;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool finishing = percent >= 100;
    return SizedBox.square(
      dimension: size,
      // The ring eases to each new percent rather than ticking.
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: percent / 100),
        duration: AppMotion.long,
        curve: AppMotion.decelerate,
        builder: (_, double v, _) => CircularProgressIndicator(
          value: finishing ? null : v,
          strokeWidth: stroke,
          strokeCap: StrokeCap.round,
          color: cs.primary,
          backgroundColor: track ?? cs.surfaceContainerHighest,
        ),
      ),
    );
  }
}

/// Background work in a viewer's top bar: a ring at the top right, which
/// brings back the work's dialog on a tap. The pill for the same work
/// under the viewer turns into it as the viewer opens, and back as it
/// closes, through [heroTag]; the pill's side draws that flight.
///
/// A plain translucent circle, not the viewer's frosted glass: over a
/// playing video each blur is redrawn every frame, and the circle is small
/// enough that a blur would not show.
class WorkRing extends StatelessWidget {
  const WorkRing({
    super.key,
    required this.heroTag,
    required this.percent,
    required this.label,
    required this.onTap,
    required this.flies,
  });

  final Object heroTag;
  final int percent;

  /// What the ring is, for screen readers.
  final String label;
  final VoidCallback onTap;

  /// False while the viewer's bar is hidden, so closing the viewer does not
  /// fly an invisible ring down into the pill.
  final bool flies;

  /// The circle's size, matching the bar's other buttons.
  static const double size = 44;

  /// The ring inside it.
  static const double ringSize = 24;

  /// The circle's tint and hairline edge, and the ring's unfilled part.
  static const Color fill = Color(0xB31C1C1E);
  static const BorderSide edge = BorderSide(
    color: Color(0x1FFFFFFF),
    width: 0.5,
  );
  static const Color track = Color(0x2EFFFFFF);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpacing.sm),
    child: Semantics(
      button: true,
      label: label,
      child: HeroMode(
        enabled: flies,
        child: Hero(
          tag: heroTag,
          createRectTween: mediaFlightTween,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(size, size),
            onPressed: onTap,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: const ShapeDecoration(
                color: fill,
                shape: CircleBorder(side: edge),
              ),
              child: ExcludeSemantics(
                child: WorkRingIndicator(
                  percent: percent,
                  size: ringSize,
                  track: track,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
