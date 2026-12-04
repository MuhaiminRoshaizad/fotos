import '../platform/native_channel.dart';

/// Tells Android whether any video in fotos is playing.
///
/// While one plays, the screen stays on, and a running save slows down to
/// leave it room: saving and playing share the phone's video chip, so a 4K
/// save at full speed makes the video stutter (SaveThrottle.kt). Once
/// nothing plays, the screen can sleep again and the save goes back to full
/// speed.
class PlaybackWatch {
  PlaybackWatch(this._send);

  static PlaybackWatch instance = PlaybackWatch(
    const NativeChannel().setWatching,
  );

  final Future<void> Function(bool on) _send;
  final Set<Object> _playing = <Object>{};

  /// Records whether [player] is playing; Android hears only when that
  /// changes whether anything plays at all.
  void report(Object player, {required bool playing}) {
    final bool before = _playing.isNotEmpty;
    playing ? _playing.add(player) : _playing.remove(player);
    if (_playing.isNotEmpty == before) return;
    // A missed message only leaves the save at the wrong speed for a
    // while, and in tests there is no Android side to hear it.
    _send(_playing.isNotEmpty).ignore();
  }
}
