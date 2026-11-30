import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/video/playback_watch.dart';

void main() {
  late List<bool> sent;
  late PlaybackWatch watch;

  setUp(() {
    sent = <bool>[];
    watch = PlaybackWatch((bool on) async => sent.add(on));
  });

  test('tells Android only when anything starts or stops playing', () {
    final Object a = Object();
    final Object b = Object();
    watch.report(a, playing: true);
    watch.report(a, playing: true);
    watch.report(b, playing: true);
    watch.report(a, playing: false);
    expect(sent, <bool>[true]);
    watch.report(b, playing: false);
    expect(sent, <bool>[true, false]);
  });

  test('a player that was never playing changes nothing', () {
    watch.report(Object(), playing: false);
    expect(sent, isEmpty);
  });

  test('a failed message is not thrown', () async {
    final PlaybackWatch failing = PlaybackWatch(
      (bool on) => Future<void>.error(Exception('no Android side')),
    );
    failing.report(Object(), playing: true);
    await Future<void>.delayed(Duration.zero);
  });
}
