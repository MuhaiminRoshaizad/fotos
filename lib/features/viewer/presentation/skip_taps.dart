import 'dart:async';

/// Turns taps on a video into skips, play/pause and show/hide controls.
///
/// Flutter's own double-tap detector reads taps in pairs: after a double
/// tap, the next tap waits up to 300 ms to see whether a partner follows,
/// and if one does the pair counts once. Tapping fast to skip a minute
/// therefore skipped late and lost taps. Here the second tap on a side
/// skips and starts a streak, and every tap in the streak skips the moment
/// it lands. A lone tap still waits the 300 ms, since only then is it
/// known not to be the start of a double tap.
class SkipTaps {
  SkipTaps({
    required this.onSkip,
    required this.onPlayToggle,
    required this.onSingleTap,
  });

  /// -1 back, 1 forward.
  final void Function(int side) onSkip;
  final void Function() onPlayToggle;
  final void Function() onSingleTap;

  static const Duration _doubleTap = Duration(milliseconds: 300);

  /// How long after a skip another tap on that side still skips.
  static const Duration streakWindow = Duration(milliseconds: 700);

  Timer? _single;
  int _singleSide = 0;
  Timer? _streak;
  int _side = 0;
  int _count = 0;

  /// The side being skipped, 0 when no streak is running.
  int get side => _side;

  /// Skips in the current streak.
  int get count => _count;

  /// A tap that has lifted, on the left (-1), middle (0) or right (1).
  void tap(int side) {
    if (side != 0 && side == _side) return _skip(side);
    final Timer? single = _single;
    if (single != null && single.isActive) {
      single.cancel();
      if (side == 0 && _singleSide == 0) return onPlayToggle();
      if (side != 0) return _skip(side);
    }
    _singleSide = side;
    _single = Timer(_doubleTap, onSingleTap);
  }

  void _skip(int side) {
    if (side != _side) _count = 0;
    _side = side;
    _count++;
    _streak?.cancel();
    _streak = Timer(streakWindow, () {
      _side = 0;
      _count = 0;
    });
    onSkip(side);
  }

  void dispose() {
    _single?.cancel();
    _streak?.cancel();
  }
}
