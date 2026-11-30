import '../platform/native_channel.dart';

/// Tells Android whether any video in fotos is playing.
///
/// Saving and playing share the phone's video chip, so a 4K save at full
/// speed makes the video being watched stutter. While one is playing, the
/// save slows down to leave it room (SaveThrottle.kt) and goes back to full
/// speed as soon as nothing plays.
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
